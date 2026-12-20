import DuetooCore
import SwiftUI

struct DevicesView: View {
    @ObservedObject var store: ControlCenterStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            Rectangle()
                .fill(BrandTheme.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if store.deviceRows.isEmpty {
                        emptyState
                    } else {
                        ForEach(store.deviceRows, id: \.deviceId) { row in
                            deviceCard(row)
                        }
                    }
                }
                .padding(24)
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Devices")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)

                Text("Manage trusted tablets, phones, permissions, and pairing")
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrandTheme.muted)
            }

            Spacer()

            HStack(spacing: 10) {
                Button {
                    store.showQRCode()
                } label: {
                    Label("QR Code", systemImage: "qrcode")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(BrandTheme.cream)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(BrandTheme.cardSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(BrandTheme.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    store.pairNewDevice()
                } label: {
                    Label(
                        store.pairingWindowRemaining > 0
                            ? "Pairing (\(store.pairingWindowRemaining)s)"
                            : "Pair New Device",
                        systemImage: "plus"
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(BrandTheme.onCopper)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(BrandTheme.warmCopperGradient)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "laptopcomputer.and.ipad")
                .font(.system(size: 28))
                .foregroundStyle(BrandTheme.muted)
            Text("No paired devices yet")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)
            Text("Connect over USB-C or Wi-Fi and click Pair New Device to link your Android tablet or phone.")
                .font(.system(size: 12.5))
                .foregroundStyle(BrandTheme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }

    private func deviceCard(_ row: DeviceRow) -> some View {
        let isSelected = store.viewState.activeDeviceId == row.deviceId
        return HStack(spacing: 14) {
            Circle()
                .fill(statusColor(for: row.status))
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(row.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)

                    if let transport = row.transport {
                        Text(ControlCenterPresenter.shortTransportLabel(transport))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(BrandTheme.sand)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color(hex: 0x2A1F16)))
                    }
                }
                Text(row.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(BrandTheme.muted)
            }

            Spacer()

            deviceActions(for: row, isSelected: isSelected)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(BrandTheme.cardSurface))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isSelected ? BrandTheme.copper.opacity(0.45) : BrandTheme.hairline, lineWidth: 1)
        )
    }

    private func deviceActions(for row: DeviceRow, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            if row.status == .connected {
                let fill: AnyShapeStyle = isSelected
                    ? AnyShapeStyle(BrandTheme.warmCopperGradient)
                    : AnyShapeStyle(Color.white.opacity(0.08))
                actionPill(
                    isSelected ? "Active" : "Select",
                    foreground: isSelected ? BrandTheme.onCopper : BrandTheme.cream,
                    fill: fill
                ) {
                    store.selectedDeviceId = row.deviceId
                    store.refresh()
                }
            }

            actionPill(
                row.permission == .control ? "Control" : "View only",
                foreground: BrandTheme.cream,
                fill: AnyShapeStyle(Color.white.opacity(0.06)),
                bordered: true
            ) {
                let next: DeviceRowAction = row.permission == .control ? .setViewOnly : .setControl
                store.performDeviceAction(next, for: row.deviceId)
            }

            if row.status == .connected {
                actionPill(
                    "Disconnect",
                    foreground: BrandTheme.muted,
                    fill: AnyShapeStyle(Color.white.opacity(0.04))
                ) {
                    store.performDeviceAction(.disconnect, for: row.deviceId)
                }
            }

            actionPill(
                "Forget",
                foreground: Color.red.opacity(0.85),
                fill: AnyShapeStyle(Color.red.opacity(0.1))
            ) {
                store.performDeviceAction(.forget, for: row.deviceId)
            }
        }
    }

    private func actionPill(
        _ title: String,
        foreground: Color,
        fill: AnyShapeStyle,
        bordered: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(fill))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(bordered ? BrandTheme.hairline : Color.clear, lineWidth: 1)
            )
            .buttonStyle(.plain)
    }

    private func statusColor(for status: DeviceRowStatus) -> Color {
        switch status {
        case .connected: return BrandTheme.emerald
        case .pendingApproval: return BrandTheme.copper
        case .trusted: return BrandTheme.muted.opacity(0.45)
        }
    }
}
