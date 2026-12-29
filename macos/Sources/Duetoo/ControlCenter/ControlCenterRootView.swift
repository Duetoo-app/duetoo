import DuetooCore
import SwiftUI

struct ControlCenterRootView: View {
    @ObservedObject var store: ControlCenterStore
    @ObservedObject private var languageStore = AppLanguageStore.shared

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
        }
        .ignoresSafeArea(.all, edges: .top)
        .environment(\.layoutDirection, languageStore.layoutDirection)
        .preferredColorScheme(.dark)
        .onChange(of: store.selectedTab) {
            store.refresh()
        }
    }
}
