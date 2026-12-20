import DuetooCore
import SwiftUI

struct ControlCenterSidebar: View {
    @Binding var selectedTab: ControlCenterTab
    let footerStatus: ControlCenterFooterStatus

    var body: some View {
        ZStack(alignment: .topLeading) {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
                .overlay(
                    LinearGradient(
                        colors: [
                            Color(hex: 0x261B12).opacity(0.45),
                            Color(hex: 0x161412).opacity(0.62),
                            Color(hex: 0x101114).opacity(0.78)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            VStack(alignment: .leading, spacing: 0) {
                // Space for native macOS traffic lights aligned with sidebar
                Color.clear.frame(height: 44)

                brandHeader
                    .padding(.horizontal, 18)
                    .padding(.bottom, 26)

                VStack(spacing: 4) {
                    ForEach(ControlCenterTab.allCases) { tab in
                        sidebarItem(tab)
                    }
                }
                .padding(.horizontal, 12)

                Spacer()

                Rectangle()
                    .fill(BrandTheme.hairline)
                    .frame(height: 1)

                deviceFooter
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
            }
        }
        .frame(width: 216)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(BrandTheme.hairline)
                .frame(width: 1)
        }
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            if let mark = BrandAssets.loadMark() {
                Image(nsImage: mark)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 22)
                    .foregroundStyle(BrandTheme.copperGradient)
            } else {
                Image(systemName: "rectangle.connected.to.line.below")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(BrandTheme.copperGradient)
            }

            Text("duetoo")
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(BrandTheme.copperGradient)
        }
    }

    private func sidebarItem(_ tab: ControlCenterTab) -> some View {
        let isActive = selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(
                        isActive ? BrandTheme.copper : BrandTheme.muted
                    )

                Text(tab.title)
                    .font(.system(size: 13.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? BrandTheme.cream : BrandTheme.cream.opacity(0.75))

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(
                        isActive
                            ? AnyShapeStyle(BrandTheme.sidebarActiveFill)
                            : AnyShapeStyle(Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(
                        isActive ? BrandTheme.copper.opacity(0.28) : Color.clear,
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var deviceFooter: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(footerStatus.isConnected ? BrandTheme.emerald : BrandTheme.muted.opacity(0.5))
                .frame(width: 8, height: 8)
                .shadow(
                    color: footerStatus.isConnected ? BrandTheme.emerald.opacity(0.6) : .clear,
                    radius: 4
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(footerStatus.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                    .lineLimit(1)

                Text(footerStatus.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(BrandTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Image(systemName: transportIconName)
                .font(.system(size: 13))
                .foregroundStyle(BrandTheme.muted)
        }
    }

    private var transportIconName: String {
        switch footerStatus.transport {
        case .usbCable: return "cable.connector"
        case .wifi: return "wifi"
        case .thisMac: return "laptopcomputer"
        case nil: return "dot.radiowaves.left.and.right"
        }
    }
}
