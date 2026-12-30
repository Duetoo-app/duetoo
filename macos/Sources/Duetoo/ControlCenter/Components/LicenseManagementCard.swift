import AppKit
import DuetooCore
import SwiftUI

/// Spec 055 — Bilingual License Management card inside Control Center Settings.
struct LicenseManagementCard: View {
    @ObservedObject private var licenseStore = TrialLicenseStore.shared
    @ObservedObject private var languageStore = AppLanguageStore.shared
    @State private var keyInput = ""
    @State private var statusBanner: String?

    private var isAr: Bool { languageStore.language == .arabic }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            activateKeyRow
            if let err = licenseStore.errorMessage {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(BrandTheme.sand)
            }
            if let statusBanner {
                Text(statusBanner)
                    .font(.system(size: 11.5))
                    .foregroundStyle(BrandTheme.emerald)
            }
            footerActions
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(BrandTheme.cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(BrandTheme.hairline, lineWidth: 1))
    }

    private var headerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(isAr ? "الرخصة والتجربة" : "License & Trial")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                if let email = licenseStore.entity?.customerEmail, !email.isEmpty {
                    Text(email)
                        .font(.system(size: 12))
                        .foregroundStyle(BrandTheme.muted)
                } else {
                    Text(
                        isAr
                            ? "أدخل مفتاح الرخصة أو فعّل تجربتك المجانية"
                            : "Activate a buy-once license key or manage your trial"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(BrandTheme.muted)
                }
            }
            Spacer()
            if let badge = licenseStore.runtimeState.badgeText(language: languageStore.language) {
                Text(badge)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(licenseStore.runtimeState.isUsable ? BrandTheme.emerald : BrandTheme.sand)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule().fill(
                            (licenseStore.runtimeState.isUsable ? BrandTheme.emerald : BrandTheme.sand)
                                .opacity(0.14)
                        )
                    )
            }
        }
    }

    private var activateKeyRow: some View {
        HStack(spacing: 8) {
            TextField(
                isAr ? "أدخل مفتاح الرخصة (DUETOO-XXXX-XXXX)" : "Enter license key (DUETOO-XXXX-XXXX)",
                text: $keyInput
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5, design: .monospaced))
            .foregroundStyle(BrandTheme.cream)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(BrandTheme.ink))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(BrandTheme.hairlineStrong, lineWidth: 1))

            Button {
                statusBanner = nil
                Task {
                    let ok = await licenseStore.activateLicenseKey(keyInput)
                    if ok {
                        keyInput = ""
                        statusBanner = isAr ? "تم تفعيل الرخصة بنجاح!" : "License activated!"
                    }
                }
            } label: {
                Text(isAr ? "تفعيل" : "Activate")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(BrandTheme.onCopper)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(BrandTheme.warmCopperGradient))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(licenseStore.isSubmitting || keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var footerActions: some View {
        HStack(spacing: 10) {
            Button {
                PostHogClient.shared.capture(.upgradeCtaClicked, properties: ["source": "settings"])
                if let url = URL(string: LicenseKeyFormatter.pricingURLString) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Text(isAr ? "الترقية لنسخة مدى الحياة" : "Upgrade (Buy Once)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.copper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(BrandTheme.copper.opacity(0.14)))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)

            Spacer()

            if licenseStore.entity != nil {
                Button {
                    statusBanner = nil
                    Task {
                        if await licenseStore.deactivateThisMac() {
                            statusBanner = isAr ? "تم فك ربط هذا الماك." : "This Mac has been deactivated."
                        }
                    }
                } label: {
                    Text(isAr ? "فك ربط هذا الماك" : "Deactivate this Mac")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.red.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.1)))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(licenseStore.isSubmitting)
            }
        }
    }
}
