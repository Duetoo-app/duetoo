import DuetooCore
import SwiftUI

struct DisplaysView: View {
    @ObservedObject var store: ControlCenterStore
    @ObservedObject private var languageStore = AppLanguageStore.shared

    private var copy: ControlCenterCopy { languageStore.controlCenterCopy }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topHeader
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            Rectangle()
                .fill(BrandTheme.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DisplayArrangementCanvas(
                        hostDisplay: store.viewState.hostDisplay,
                        externalDisplays: store.viewState.externalDisplays,
                        connectedDisplays: store.viewState.connectedDisplays,
                        isStreaming: store.viewState.isActiveDeviceStreaming,
                        physicalAnchorsProvider: { store.physicalAnchors() },
                        deviceBoundsProvider: { store.displayBounds(for: $0) },
                        onSelectDevice: { deviceId in
                            store.selectDevice(deviceId, openDevicesTab: false)
                        },
                        onMoveDisplay: { deviceId, originX, originY, placement in
                            store.moveDisplay(
                                deviceId: deviceId,
                                toOriginX: originX,
                                originY: originY,
                                placement: placement
                            )
                        },
                        onToggleStreaming: { store.toggleStreaming() },
                        onPairNewDevice: { store.pairNewDevice() }
                    )

                    bentoGrid
                }
                .padding(24)
            }
        }
    }

    private var topHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(copy.displaysTitle)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)

                Text(store.viewState.headerSubtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrandTheme.muted)
                    .lineLimit(1)
            }

            Spacer()

            TelemetryStatusPill(telemetry: store.viewState.telemetry)
        }
    }

    private var bentoGrid: some View {
        let hasDevice = store.viewState.activeDeviceId != nil

        return LazyVGrid(columns: columns, spacing: 14) {
            BentoFeatureCard(
                title: copy.displayModeTitle,
                subtitle: copy.displayModeSubtitle
            ) {
                DisplayModeSegmentedControl(
                    mode: store.viewState.displayMode,
                    isDisabled: !hasDevice
                ) { mode in
                    store.setDisplayMode(mode)
                }
            }

            BentoFeatureCard(
                icon: "sparkles.tv",
                title: copy.sharpnessTitle,
                subtitle: store.viewState.sharpnessSubtitle,
                footerNote: store.viewState.sharpnessHevcEnabled
                    ? copy.sharpnessFooterOn
                    : copy.sharpnessFooterOff,
                isOn: Binding(
                    get: { store.viewState.sharpnessHevcEnabled },
                    set: { store.setSharpnessHevc($0) }
                )
            )

            BentoFeatureCard(
                icon: "clipboard",
                title: copy.sharedClipboardTitle,
                subtitle: copy.sharedClipboardSubtitle,
                isOn: Binding(
                    get: { store.viewState.sharedClipboardEnabled },
                    set: { store.setSharedClipboard($0) }
                ),
                isDisabled: !hasDevice
            )

            BentoFeatureCard(
                icon: "doc.on.doc",
                title: copy.fileDropTitle,
                subtitle: copy.fileDropSubtitle,
                isOn: Binding(
                    get: { store.viewState.fileDropEnabled },
                    set: { store.setFileDrop($0) }
                ),
                isDisabled: !hasDevice
            )

            BentoFeatureCard(
                icon: "bell",
                title: copy.notificationsTitle,
                subtitle: copy.notificationsSubtitle,
                isOn: Binding(
                    get: { store.viewState.androidNotificationsEnabled },
                    set: { store.setAndroidNotifications($0) }
                ),
                isDisabled: !hasDevice
            )

            BentoFeatureCard(
                icon: "bolt",
                title: copy.zeroTapTitle,
                subtitle: copy.zeroTapSubtitle,
                isOn: Binding(
                    get: { store.viewState.zeroTapAutoConnectEnabled },
                    set: { store.setZeroTapAutoConnect($0) }
                )
            )
        }
    }
}
