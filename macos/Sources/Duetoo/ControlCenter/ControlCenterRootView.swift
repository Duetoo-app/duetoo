import DuetooCore
import SwiftUI

struct ControlCenterRootView: View {
    @ObservedObject var store: ControlCenterStore
    @ObservedObject private var languageStore = AppLanguageStore.shared
    @ObservedObject private var licenseStore = TrialLicenseStore.shared
    @ObservedObject private var updateStore = AppUpdateStore.shared

    var body: some View {
        HStack(spacing: 0) {
            ControlCenterSidebar(
                selectedTab: $store.selectedTab,
                isDevicesExpanded: $store.isDevicesSidebarExpanded,
                deviceRows: store.deviceRows,
                selectedDeviceId: store.selectedDeviceId ?? store.viewState.activeDeviceId,
                onSelectDevice: { deviceId in
                    store.selectDevice(deviceId, openDevicesTab: true)
                },
                footerStatus: store.viewState.footerStatus
            )

            ZStack {
                BrandTheme.ink

                VStack(spacing: 0) {
                    if case .optionalUpdate(let release) = updateStore.decision {
                        AppUpdateBanner(release: release)
                    }
                    if case .expired = licenseStore.runtimeState {
                        TrialExpiredBanner {
                            store.selectedTab = .settings
                        }
                    }

                    Group {
                        switch store.selectedTab {
                        case .displays:
                            DisplaysView(store: store)
                        case .devices:
                            DevicesView(store: store)
                        case .fileDrop:
                            FileDropTabView(store: store)
                        case .clipboard:
                            ClipboardView(store: store)
                        case .settings:
                            SettingsView(store: store)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }

                if case .forcedUpdate(let release) = updateStore.decision {
                    ForcedUpdateOverlay(release: release)
                }
            }
        }
        .ignoresSafeArea(.all, edges: .top)
        .environment(\.layoutDirection, languageStore.layoutDirection)
        .environment(\.locale, languageStore.locale)
        .preferredColorScheme(.dark)
        .onChange(of: store.selectedTab) {
            store.refresh()
        }
    }
}
