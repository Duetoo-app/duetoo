import DuetooCore
import SwiftUI

struct ControlCenterSidebar: View {
    @Binding var selectedTab: ControlCenterTab
    @Binding var isDevicesExpanded: Bool
    let deviceRows: [DeviceRow]
    let selectedDeviceId: Data?
    let onSelectDevice: (Data) -> Void
    let footerStatus: ControlCenterFooterStatus
    @ObservedObject private var languageStore = AppLanguageStore.shared
    @ObservedObject private var licenseStore = TrialLicenseStore.shared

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
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)

                VStack(spacing: 4) {
                    ForEach(ControlCenterTab.allCases) { tab in
                        sidebarItem(tab)

                        if tab == .devices, isDevicesExpanded, !deviceRows.isEmpty {
                            pairedDevicesSublist
                        }
                    }
                }
                .padding(.horizontal, 12)

                Spacer()

                if let badge = licenseStore.runtimeState.badgeText(language: languageStore.language) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(licenseStore.runtimeState.isUsable ? BrandTheme.copper : BrandTheme.sand)
                            .frame(width: 6, height: 6)
                        Text(badge)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(BrandTheme.cream)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(BrandTheme.copper.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(BrandTheme.copper.opacity(0.32), lineWidth: 1))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }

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
        Group {
            if let lockup = BrandAssets.loadLockup() {
                Image(nsImage: lockup)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 58)
                    .accessibilityLabel("Duetoo")
            } else if let mark = BrandAssets.loadMark() {
                Image(nsImage: mark)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 42, height: 28)
                    .accessibilityLabel("Duetoo")
            }
        }
    }

    private func sidebarItem(_ tab: ControlCenterTab) -> some View {
        let isActive = selectedTab == tab
        let showsChevron = tab == .devices && !deviceRows.isEmpty

        return HStack(spacing: 0) {
            sidebarItemButton(tab, isActive: isActive)
            if showsChevron {
                devicesChevronButton(isActive: isActive)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, showsChevron ? 6 : 12)
        .padding(.vertical, 8)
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
    }

    private func sidebarItemButton(_ tab: ControlCenterTab, isActive: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedTab = tab
                if tab == .devices, !isDevicesExpanded {
                    isDevicesExpanded = true
                }
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(isActive ? BrandTheme.copper : BrandTheme.muted)

                Text(languageStore.controlCenterCopy.tabTitle(tab))
                    .font(.system(size: 13.5, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? BrandTheme.cream : BrandTheme.cream.opacity(0.75))

                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func devicesChevronButton(isActive: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                isDevicesExpanded.toggle()
            }
        } label: {
            Image(systemName: isDevicesExpanded ? "chevron.down" : "chevron.right")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isActive ? BrandTheme.sand : BrandTheme.muted)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var pairedDevicesSublist: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(deviceRows, id: \.deviceId) { row in
                let isSelected = (selectedTab == .devices || selectedTab == .displays)
                    && selectedDeviceId == row.deviceId
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        onSelectDevice(row.deviceId)
                    }
                } label: {
                    HStack(spacing: 9) {
                        Circle()
                            .fill(dotColor(for: row.status))
                            .frame(width: 7, height: 7)
                            .shadow(
                                color: row.status == .connected
                                    ? BrandTheme.emerald.opacity(0.55)
                                    : .clear,
                                radius: 3
                            )

                        Text(row.name)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(
                                row.status == .connected || isSelected
                                    ? BrandTheme.cream
                                    : BrandTheme.muted
                            )
                            .lineLimit(1)

                        Spacer()
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(isSelected ? Color.white.opacity(0.06) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }

    private func dotColor(for status: DeviceRowStatus) -> Color {
        switch status {
        case .connected: return BrandTheme.emerald
        case .pendingApproval: return BrandTheme.copper
        case .trusted: return BrandTheme.muted.opacity(0.45)
        }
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
