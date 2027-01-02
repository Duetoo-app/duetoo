import DuetooCore
import SwiftUI

struct DevicesView: View {
    @ObservedObject var store: ControlCenterStore
    @ObservedObject private var languageStore = AppLanguageStore.shared
    @State private var overflowDeviceId: Data?

    private var copy: ControlCenterCopy { languageStore.controlCenterCopy }

    private static let heroQuickActions: [DeviceHubFeature] = [
        .extendDisplay,
        .reverseCast,
        .fileDrop,
        .sharedClipboard
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 26)
                .padding(.top, 22)
                .padding(.bottom, 16)

            Rectangle()
                .fill(BrandTheme.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let hero = heroDevice {
                        heroDeviceCard(hero)

                        let others = store.deviceRows.filter { $0.deviceId != hero.deviceId }
                        if !others.isEmpty {
                            otherPairedDevicesSection(others)
                        }
                    } else {
                        emptyState
                    }
                }
                .padding(26)
            }
        }
    }

    private var heroDevice: DeviceRow? {
        if let selectedId = store.selectedDeviceId,
           let matched = store.deviceRows.first(where: { $0.deviceId == selectedId }) {
            return matched
        }
        return store.deviceRows.first(where: { $0.status == .connected })
            ?? store.deviceRows.first
    }

    // MARK: - Top Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(copy.devicesTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)

                Text(copy.devicesSubtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrandTheme.muted)
            }

            Spacer()

            Button {
                store.pairNewDevice()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .bold))
                    Text(
                        store.pairingWindowRemaining > 0
                            ? copy.pairingCountdown(store.pairingWindowRemaining)
                            : copy.pairDeviceButton
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(BrandTheme.onCopper)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(BrandTheme.warmCopperGradient)
                )
                .shadow(color: BrandTheme.copper.opacity(0.28), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Hero Device Card

    private func heroDeviceCard(_ row: DeviceRow) -> some View {
        let isConnected = row.status == .connected
        let formFactor = store.formFactor(for: row)

        return HStack(alignment: .center, spacing: 20) {
            DeviceHardwarePreview(
                formFactor: formFactor,
                metrics: store.bezelMetrics(for: row),
                isConnected: isConnected,
                isLive: store.isPreviewLive(for: row),
                isReverseCasting: store.isReverseCastingByDevice[row.deviceId] ?? false,
                previewImage: store.previewImagesByDevice[row.deviceId],
                onTapCast: {
                    store.triggerQuickAction(.reverseCast, for: row.deviceId)
                },
                onTapReconnect: row.status == .trusted
                    ? { store.wakeCoordinator.reconnect(deviceId: row.deviceId) }
                    : nil
            )

            heroCardDetails(row: row, formFactor: formFactor, isConnected: isConnected)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isConnected ? BrandTheme.copper.opacity(0.22) : BrandTheme.hairline,
                    lineWidth: 1
                )
        )
    }

    private func heroCardDetails(
        row: DeviceRow,
        formFactor: DeviceFormFactor,
        isConnected: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(row.name)
                        .font(.system(size: 23, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                        .lineLimit(1)

                    DeviceTelemetryPills(
                        row: row,
                        telemetry: store.telemetryByDevice[row.deviceId],
                        latencyMs: store.latencyMsByDevice[row.deviceId]
                    )
                }

                Spacer()

                heroOverflowMenu(for: row)
            }

            Text(heroDescription(for: row, formFactor: formFactor))
                .font(.system(size: 12.5))
                .foregroundStyle(BrandTheme.muted)
                .lineLimit(2)

            if row.status == .trusted {
                WakeReconnectBanner(
                    deviceId: row.deviceId,
                    deviceName: row.name,
                    coordinator: store.wakeCoordinator,
                    onReconnect: { store.wakeCoordinator.reconnect(deviceId: row.deviceId) },
                    onCancel: { store.wakeCoordinator.cancel(deviceId: row.deviceId) },
                    onPairAgain: { store.pairNewDevice() },
                    onRemove: { store.performDeviceAction(.forget, for: row.deviceId) }
                )
            }

            quickActionsRow(for: row, isConnected: isConnected)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heroDescription(
        for row: DeviceRow,
        formFactor: DeviceFormFactor
    ) -> String {
        let hardware = formFactor == .phone ? "phone" : "tablet"
        switch row.status {
        case .connected:
            let modeText = row.displayMode == .extend
                ? "extended display"
                : "mirrored display"
            return "Connected as \(modeText) and companion \(hardware) · Low latency link"
        case .pendingApproval:
            return "Waiting for pairing approval on this Mac"
        case .trusted:
            return "Paired \(hardware) in standby · Open Duetoo on device to connect"
        }
    }

    private func quickActionsRow(
        for row: DeviceRow,
        isConnected: Bool
    ) -> some View {
        HStack(spacing: 9) {
            ForEach(Self.heroQuickActions) { feature in
                QuickActionTile(
                    feature: feature,
                    deviceName: row.name,
                    launchState: store.quickActionState(
                        for: row.deviceId,
                        feature: feature
                    ),
                    isFeatureActive: isFeatureActive(feature, for: row),
                    isEnabled: isConnected
                ) {
                    store.triggerQuickAction(feature, for: row.deviceId)
                }
            }
            webcamQuickActionTile(for: row, isEnabled: isConnected)
        }
    }

    private func webcamQuickActionTile(
        for row: DeviceRow,
        isEnabled: Bool
    ) -> some View {
        Button {
            store.requestWebcam(for: row.deviceId)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "video.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isEnabled ? BrandTheme.copper : BrandTheme.muted)
                Text("Webcam")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isEnabled ? BrandTheme.cream : BrandTheme.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(BrandTheme.inkRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(BrandTheme.hairline, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.45)
        .help("Use \(row.name) camera as a Mac webcam")
    }

    private func isFeatureActive(
        _ feature: DeviceHubFeature,
        for row: DeviceRow
    ) -> Bool {
        guard row.status == .connected else { return false }
        switch feature {
        case .extendDisplay:
            return store.isStreaming && row.displayMode == .extend
        case .reverseCast:
            return false
        case .fileDrop:
            return row.filesEnabled
        case .sharedClipboard:
            return (store.clipboardModes[row.deviceId] ?? .off) != .off
        case .notifications:
            return store.notificationsEnabled[row.deviceId] ?? false
        }
    }

    private func heroOverflowMenu(for row: DeviceRow) -> some View {
        let isPresented = Binding<Bool>(
            get: { overflowDeviceId == row.deviceId },
            set: { if !$0 { overflowDeviceId = nil } }
        )
        return Button {
            overflowDeviceId = (overflowDeviceId == row.deviceId) ? nil : row.deviceId
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(BrandTheme.muted)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(BrandTheme.inkRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(BrandTheme.hairline, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: isPresented, arrowEdge: .bottom) {
            overflowPopoverContent(for: row)
        }
    }

    // MARK: - Helpers
}

private extension DevicesView {
    func overflowPopoverContent(for row: DeviceRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if row.status == .trusted {
                popoverButton(
                    L10n.string("wake.action.reconnect", language: languageStore.language),
                    icon: "arrow.triangle.2.circlepath"
                ) {
                    store.wakeCoordinator.reconnect(deviceId: row.deviceId)
                }
                Divider()
            }
            if row.status == .connected {
                popoverButton(copy.useAsWebcamMenu, icon: "video.fill") {
                    store.requestWebcam(for: row.deviceId)
                }
                popoverButton(copy.requestNotificationsMenu, icon: "bell.badge") {
                    store.triggerQuickAction(.notifications, for: row.deviceId)
                }
                Divider()
            }
            popoverButton(
                row.permission == .control
                    ? copy.switchToViewOnlyMenu
                    : copy.allowTouchControlMenu,
                icon: row.permission == .control ? "eye" : "hand.tap"
            ) {
                let next: DeviceRowAction = row.permission == .control
                    ? .setViewOnly
                    : .setControl
                performDeferred(next, for: row.deviceId)
            }
            popoverButton(copy.showPairingQrMenu, icon: "qrcode") {
                store.showQRCode()
            }
            if row.status == .connected {
                Divider()
                popoverButton(copy.disconnectMenu, icon: "wifi.slash") {
                    performDeferred(.disconnect, for: row.deviceId)
                }
            }
            Divider()
            popoverButton(copy.forgetDeviceMenu, icon: "trash", destructive: true) {
                performDeferred(.forget, for: row.deviceId)
            }
        }
        .padding(8)
        .frame(width: 220)
        .environment(\.layoutDirection, languageStore.layoutDirection)
    }

    func popoverButton(
        _ title: String,
        icon: String,
        destructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            overflowDeviceId = nil
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5))
                Spacer()
            }
            .foregroundStyle(destructive ? Color.red : BrandTheme.cream)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func performDeferred(_ action: DeviceRowAction, for deviceId: Data) {
        DispatchQueue.main.async {
            store.performDeviceAction(action, for: deviceId)
        }
    }

    // MARK: - Other Paired Devices Strip

    private func otherPairedDevicesSection(_ others: [DeviceRow]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(copy.otherPairedDevicesHeader)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(BrandTheme.muted)

            VStack(spacing: 10) {
                ForEach(others, id: \.deviceId) { row in
                    otherPairedDeviceRow(row)
                }
            }
        }
    }

    private func otherPairedDeviceRow(_ row: DeviceRow) -> some View {
        let formFactor = store.formFactor(for: row)
        let isConnected = row.status == .connected

        return HStack(spacing: 14) {
            Image(systemName: formFactor == .phone ? "iphone" : "ipad.landscape")
                .font(.system(size: 19, weight: .light))
                .foregroundStyle(isConnected ? BrandTheme.copper : BrandTheme.sand.opacity(0.65))
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(row.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)

                Text(
                    isConnected
                        ? "Connected · \(ControlCenterPresenter.shortTransportLabel(row.transport))"
                        : copy.readyToConnectSubtitle
                )
                .font(.system(size: 12))
                .foregroundStyle(BrandTheme.muted)
            }

            Spacer()

            connectStripButton(for: row, isConnected: isConnected)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }

    private func connectStripButton(for row: DeviceRow, isConnected: Bool) -> some View {
        Button {
            store.selectDevice(row.deviceId, openDevicesTab: true)
            if !isConnected {
                store.pairNewDevice()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isConnected ? "checkmark.circle" : "wifi")
                    .font(.system(size: 11.5, weight: .medium))
                Text(isConnected ? copy.inspectButton : copy.connectButton)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(BrandTheme.cream)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(BrandTheme.inkRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(BrandTheme.hairlineStrong, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "laptopcomputer.and.ipad")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(BrandTheme.copperGradient)

            Text(copy.noPairedDevicesTitle)
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            Text(copy.noPairedDevicesBody)
            .font(.system(size: 12.5))
            .foregroundStyle(BrandTheme.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 380)

            Button {
                store.showQRCode()
            } label: {
                Label(copy.showQrCodeButton, systemImage: "qrcode")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(BrandTheme.inkRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(BrandTheme.hairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }
}
