import DuetooCore
import SwiftUI

/// Interactive quick action tile with inline on-demand permission handshake pulse state.
struct QuickActionTile: View {
    let feature: DeviceHubFeature
    let deviceName: String
    let launchState: FeatureLaunchState
    let isFeatureActive: Bool
    let isEnabled: Bool
    let action: () -> Void

    @State private var isHovering = false
    @State private var pulse = false

    private var isAwaitingPermission: Bool {
        if case .awaitingPermission = launchState { return true }
        return false
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: feature.systemImage)
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(iconStyle)
                    .opacity(isAwaitingPermission ? (pulse ? 0.45 : 1.0) : 1.0)

                Text(feature.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isEnabled ? BrandTheme.cream : BrandTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                if let subtitle = statusSubtitle {
                    Text(subtitle.text)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(subtitle.color)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .opacity(isAwaitingPermission ? (pulse ? 0.55 : 1.0) : 1.0)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 82)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tileBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(tileBorder, lineWidth: isAwaitingPermission ? 1.25 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.48)
        .onHover { hovering in
            isHovering = hovering
        }
        .onChange(of: isAwaitingPermission) { _, awaiting in
            updatePulse(awaiting)
        }
        .onAppear {
            updatePulse(isAwaitingPermission)
        }
    }

    private func updatePulse(_ awaiting: Bool) {
        if awaiting {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        } else {
            withAnimation(.default) {
                pulse = false
            }
        }
    }

    private var iconStyle: AnyShapeStyle {
        switch launchState {
        case .started:
            return AnyShapeStyle(BrandTheme.emerald)
        case .failed:
            return AnyShapeStyle(Color.orange)
        case .awaitingPermission, .requesting:
            return AnyShapeStyle(BrandTheme.copperGradient)
        case .idle:
            return AnyShapeStyle(
                isFeatureActive ? BrandTheme.copperGradient : BrandTheme.warmCopperGradient
            )
        }
    }

    private var tileBackground: Color {
        if isAwaitingPermission {
            return Color(hex: 0x241B13)
        }
        if isHovering && isEnabled {
            return Color(hex: 0x232732)
        }
        return BrandTheme.inkRaised
    }

    private var tileBorder: Color {
        switch launchState {
        case .awaitingPermission, .requesting:
            return BrandTheme.copper.opacity(pulse ? 0.85 : 0.4)
        case .started:
            return BrandTheme.emerald.opacity(0.45)
        case .failed:
            return Color.orange.opacity(0.45)
        case .idle:
            if isHovering && isEnabled {
                return BrandTheme.copper.opacity(0.35)
            }
            return isFeatureActive
                ? BrandTheme.copper.opacity(0.24)
                : BrandTheme.hairline
        }
    }

    private var statusSubtitle: (text: String, color: Color)? {
        switch launchState {
        case .idle:
            return nil
        case .requesting:
            return ("Starting…", BrandTheme.sand)
        case .awaitingPermission:
            return ("Approve on \(deviceName)…", BrandTheme.copper)
        case .started:
            return ("Started", BrandTheme.emerald)
        case .failed(let message):
            return (message, Color.orange)
        }
    }
}
