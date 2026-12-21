import DuetooCore
import SwiftUI

struct DisplaysView: View {
    @ObservedObject var store: ControlCenterStore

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
                Text("Displays")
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
                title: "Display Mode",
                subtitle: "Add Android tablet as an extra desktop screen"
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
                title: "Sharpness & HEVC",
                subtitle: store.viewState.sharpnessSubtitle,
                footerNote: store.viewState.sharpnessHevcEnabled
                    ? "Optimized video encoding enabled"
                    : "Balanced encoding active",
                isOn: Binding(
                    get: { store.viewState.sharpnessHevcEnabled },
                    set: { store.setSharpnessHevc($0) }
                )
            )

            BentoFeatureCard(
                icon: "clipboard",
                title: "Shared Clipboard",
                subtitle: "Copy text and images on one device, paste on the other",
                isOn: Binding(
                    get: { store.viewState.sharedClipboardEnabled },
                    set: { store.setSharedClipboard($0) }
                ),
                isDisabled: !hasDevice
            )

            BentoFeatureCard(
                icon: "doc.on.doc",
                title: "File Drop",
                subtitle: "Drag & drop files between Mac and Android",
                isOn: Binding(
                    get: { store.viewState.fileDropEnabled },
                    set: { store.setFileDrop($0) }
                ),
                isDisabled: !hasDevice
            )

            BentoFeatureCard(
                icon: "bell",
                title: "Android Notifications",
                subtitle: "See mobile alerts directly in macOS Notification Center",
                isOn: Binding(
                    get: { store.viewState.androidNotificationsEnabled },
                    set: { store.setAndroidNotifications($0) }
                ),
                isDisabled: !hasDevice
            )

            BentoFeatureCard(
                icon: "bolt",
                title: "Zero-Tap Auto-Connect",
                subtitle: "Trusted devices reconnect instantly",
                isOn: Binding(
                    get: { store.viewState.zeroTapAutoConnectEnabled },
                    set: { store.setZeroTapAutoConnect($0) }
                )
            )
        }
    }
}
