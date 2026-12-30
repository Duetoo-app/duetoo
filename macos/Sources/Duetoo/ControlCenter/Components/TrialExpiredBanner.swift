import AppKit
import DuetooCore
import SwiftUI

/// Spec 055 — Graceful non-destructive Trial/Beta Expired banner in Control Center.
struct TrialExpiredBanner: View {
    let onOpenLicenseSettings: () -> Void
    @ObservedObject private var languageStore = AppLanguageStore.shared

    private var isAr: Bool { languageStore.language == .arabic }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(BrandTheme.copper)

            VStack(alignment: .leading, spacing: 2) {
                Text(isAr ? "انتهت الفترة التجريبية لـ Duetoo" : "Your Duetoo trial has ended")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                Text(
                    isAr
                        ? "أجهزتك المقترنة محفوظة. أدخل مفتاح الرخصة أو احصل على نسخة مدى الحياة للمتابعة."
                        : "Your paired devices are safe. Enter a license key or buy once to keep going."
                )
                .font(.system(size: 12))
                .foregroundStyle(BrandTheme.muted)
            }

            Spacer()

            Button {
                onOpenLicenseSettings()
            } label: {
                Text(isAr ? "إدخال مفتاح" : "Enter Key")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)

            Button {
                PostHogClient.shared.capture(.upgradeCtaClicked, properties: ["source": "expired_banner"])
                if let url = URL(string: LicenseKeyFormatter.pricingURLString) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Text(isAr ? "ترقية الآن" : "Upgrade Now")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(BrandTheme.onCopper)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(BrandTheme.warmCopperGradient))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(BrandTheme.copper.opacity(0.12))
        .overlay(alignment: .bottom) {
            Rectangle().fill(BrandTheme.copper.opacity(0.35)).frame(height: 1)
        }
    }
}
