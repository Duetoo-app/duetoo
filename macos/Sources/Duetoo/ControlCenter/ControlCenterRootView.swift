import DuetooCore
import SwiftUI

struct ControlCenterRootView: View {
    @ObservedObject var store: ControlCenterStore

    var body: some View {
        HStack(spacing: 0) {
            ControlCenterSidebar(
                selectedTab: $store.selectedTab,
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
        .preferredColorScheme(.dark)
    }
}
