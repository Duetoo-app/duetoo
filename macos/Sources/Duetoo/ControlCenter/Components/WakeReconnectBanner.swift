import DuetooCore
import SwiftUI

/// Spec 060 — Bilingual Desktop Reconnect & Wake status bar for offline paired devices.
struct WakeReconnectBanner: View {
    let deviceId: Data
    let deviceName: String
    @ObservedObject var coordinator: WakeReconnectCoordinator
    let onReconnect: () -> Void
    let onCancel: () -> Void
    let onPairAgain: () -> Void
    let onRemove: () -> Void

    @ObservedObject private var languageStore = AppLanguageStore.shared

    private var lang: AppLanguage { languageStore.language }
    private var state: WakeReconnectState { coordinator.state(for: deviceId) }

    var body: some View {
        HStack(spacing: 12) {
            statusIcon

            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                if let subtitle = statusSubtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(BrandTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            actionButtons
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(BrandTheme.inkRaised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(borderColor, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch state {
        case .searching, .connecting:
            ProgressView()
                .controlSize(.small)
                .tint(BrandTheme.copper)
        case .awaitingApproval:
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 14))
                .foregroundStyle(BrandTheme.copper)
        case .idle:
            Image(systemName: "bolt.horizontal.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(BrandTheme.copper)
        case .declined, .timedOut, .unreachable, .busyWithOtherHost:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(BrandTheme.sand)
        case .appNotInstalled, .pairingReset, .forgottenByPeer:
            Image(systemName: "link.badge.plus")
                .font(.system(size: 14))
                .foregroundStyle(Color.red.opacity(0.85))
        }
    }

    private var borderColor: Color {
        switch state {
        case .awaitingApproval, .searching, .connecting:
            return BrandTheme.copper.opacity(0.45)
        case .pairingReset, .forgottenByPeer, .appNotInstalled:
            return Color.red.opacity(0.4)
        default:
            return BrandTheme.hairline
        }
    }

    private var statusTitle: String {
        switch state {
        case .idle:
            return L10n.string("wake.idle.title", language: lang)
        case .searching:
            return String(format: L10n.string("wake.searching.title", language: lang), deviceName)
        case .awaitingApproval:
            return String(format: L10n.string("wake.awaiting.title", language: lang), deviceName)
        case .connecting:
            return L10n.string("wake.connecting.title", language: lang)
        case .declined:
            return String(format: L10n.string("wake.declined.title", language: lang), deviceName)
        case .timedOut:
            return String(format: L10n.string("wake.timeout.title", language: lang), deviceName)
        case .unreachable:
            return String(format: L10n.string("wake.unreachable.title", language: lang), deviceName)
        case .appNotInstalled:
            return String(format: L10n.string("wake.not_installed.title", language: lang), deviceName)
        case .pairingReset:
            return String(format: L10n.string("wake.pairing_reset.title", language: lang), deviceName)
        case .forgottenByPeer:
            return String(format: L10n.string("wake.forgotten.title", language: lang), deviceName)
        case .busyWithOtherHost:
            return String(format: L10n.string("wake.busy.title", language: lang), deviceName)
        }
    }

    private var statusSubtitle: String? {
        switch state {
        case .idle:
            return L10n.string("wake.idle.subtitle", language: lang)
        case .awaitingApproval:
            return L10n.string("wake.awaiting.subtitle", language: lang)
        case .unreachable:
            return L10n.string("wake.unreachable.subtitle", language: lang)
        case .pairingReset, .forgottenByPeer:
            return L10n.string("wake.pairing_reset.subtitle", language: lang)
        default:
            return nil
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch state {
        case .idle:
            copperButton(L10n.string("wake.action.reconnect", language: lang), action: onReconnect)
        case .searching, .awaitingApproval, .connecting:
            ghostButton(L10n.string("wake.action.cancel", language: lang), action: onCancel)
        case .declined, .timedOut, .unreachable, .busyWithOtherHost, .appNotInstalled:
            copperButton(L10n.string("wake.action.retry", language: lang), action: onReconnect)
        case .pairingReset, .forgottenByPeer:
            HStack(spacing: 6) {
                ghostButton(L10n.string("wake.action.remove", language: lang), action: onRemove)
                copperButton(L10n.string("wake.action.pair_again", language: lang), action: onPairAgain)
            }
        }
    }

    private func copperButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(BrandTheme.onCopper)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(BrandTheme.warmCopperGradient))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func ghostButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(BrandTheme.cream)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(BrandTheme.cardSurface))
                .overlay(Capsule().stroke(BrandTheme.hairlineStrong, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
