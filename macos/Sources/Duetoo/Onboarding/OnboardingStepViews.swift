import DuetooCore
import SwiftUI

// MARK: - Step 1: Welcome

struct OnboardingWelcomeStep: View {
    var body: some View {
        HStack(spacing: 42) {
            VStack(alignment: .leading, spacing: 16) {
                Text("MAC + ANDROID · ONE WORKSPACE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(BrandTheme.copper)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Your Android tablet.")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(BrandTheme.cream)
                    Text("Now a Mac display.")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(BrandTheme.copperGradient)
                }

                Text(
                    "Extend your Mac screen, drop files, share your mouse, " +
                    "and control your Android device — 100% local over Wi-Fi or USB-C."
                )
                .font(.system(size: 14.5))
                .foregroundStyle(BrandTheme.muted)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    trustPill("Zero Cloud")
                    trustPill("Wi-Fi & USB-C")
                    trustPill("No Google Services")
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            welcomeDualDeviceVisual
                .frame(width: 310, height: 240)
        }
    }

    private func trustPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(BrandTheme.cream.opacity(0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(BrandTheme.cardSurface))
            .overlay(Capsule().stroke(BrandTheme.hairlineStrong, lineWidth: 1))
    }

    private var welcomeDualDeviceVisual: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(BrandTheme.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(BrandTheme.hairlineStrong, lineWidth: 1)
                )

            HStack(spacing: 18) {
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(BrandTheme.inkRaised)
                        .frame(width: 126, height: 84)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(BrandTheme.hairlineStrong, lineWidth: 1.5)
                        )
                        .overlay(
                            Image(systemName: "laptopcomputer")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(BrandTheme.cream)
                        )
                    Text("Mac")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrandTheme.muted)
                }

                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(BrandTheme.copper)

                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(BrandTheme.inkRaised)
                        .frame(width: 96, height: 74)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(BrandTheme.copper.opacity(0.65), lineWidth: 1.5)
                        )
                        .overlay(
                            Image(systemName: "ipad.landscape")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(BrandTheme.copper)
                        )
                    Text("Android")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(BrandTheme.copper)
                }
            }
        }
    }
}

// MARK: - Step 2: Live Permissions

struct OnboardingPermissionsStep: View {
    let permissions: OnboardingPermissionSnapshot
    let onOpenSettings: (OnboardingPermissionKind) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 40) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Two switches,")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(BrandTheme.cream)
                    Text("then you connect.")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(BrandTheme.copperGradient)
                }

                Text(
                    "macOS asks once. The next step opens automatically " +
                    "as soon as both switches are on."
                )
                .font(.system(size: 14.5))
                .foregroundStyle(BrandTheme.muted)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 300, alignment: .leading)

            VStack(spacing: 14) {
                permissionCard(
                    kind: .screenRecording,
                    isGranted: permissions.screenRecording,
                    isExpanded: permissions.activeMissingPermission == .screenRecording
                )
                permissionCard(
                    kind: .accessibility,
                    isGranted: permissions.accessibility,
                    isExpanded: permissions.activeMissingPermission == .accessibility
                )
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func permissionCard(
        kind: OnboardingPermissionKind,
        isGranted: Bool,
        isExpanded: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            permissionCardHeader(kind: kind, isGranted: isGranted)
            if isExpanded && !isGranted {
                settingsMockupPreview(kind: kind)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(BrandTheme.cardSurface))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    isExpanded && !isGranted
                        ? BrandTheme.copper.opacity(0.75)
                        : BrandTheme.hairlineStrong,
                    lineWidth: isExpanded && !isGranted ? 1.5 : 1
                )
        )
    }

    private func permissionCardHeader(
        kind: OnboardingPermissionKind,
        isGranted: Bool
    ) -> some View {
        let iconName = isGranted
            ? "checkmark"
            : (kind == .screenRecording ? "rectangle.inset.filled.and.person.filled" : "accessibility")
        return HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(isGranted ? BrandTheme.emerald : BrandTheme.inkRaised)
                    .frame(width: 32, height: 32)
                Image(systemName: iconName)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(isGranted ? BrandTheme.ink : BrandTheme.cream)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                Text(kind.explanation)
                    .font(.system(size: 12.5))
                    .foregroundStyle(BrandTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            if isGranted {
                Text("On")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BrandTheme.emerald)
            } else {
                Button {
                    onOpenSettings(kind)
                } label: {
                    Text("Open System Settings")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(BrandTheme.cream))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func settingsMockupPreview(kind: OnboardingPermissionKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kind.settingsBreadcrumb)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(BrandTheme.muted)

            HStack {
                HStack(spacing: 8) {
                    if let mark = BrandAssets.loadMark() {
                        Image(nsImage: mark)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                    }
                    Text("Duetoo")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                }
                Spacer()
                ZStack(alignment: .trailing) {
                    Capsule()
                        .fill(BrandTheme.emerald)
                        .frame(width: 34, height: 20)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 16, height: 16)
                        .padding(2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(BrandTheme.ink))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(BrandTheme.hairline, lineWidth: 1))

            if let tip = kind.settingsTip {
                Text(tip)
                    .font(.system(size: 11.5))
                    .foregroundStyle(BrandTheme.sand)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(BrandTheme.inkRaised.opacity(0.7)))
    }
}
