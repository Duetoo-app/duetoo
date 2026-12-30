import AppKit
import DuetooCore
import SwiftUI

/// Spec 058 — Bilingual Optional Update banner & blocking Forced Update overlay.
struct AppUpdateBanner: View {
    let release: AppReleaseInfo
    @ObservedObject private var languageStore = AppLanguageStore.shared
    private var isAr: Bool { languageStore.language == .arabic }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(BrandTheme.emerald)

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    isAr
                        ? "تحديث جديد متاح (الإصدار \(release.latestVersion))"
                        : "New Duetoo update available (v\(release.latestVersion))"
                )
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

                let notes = release.releaseNotes(for: languageStore.language)
                if !notes.isEmpty {
                    Text(notes)
                        .font(.system(size: 11.5))
                        .foregroundStyle(BrandTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                if let url = URL(string: release.downloadUrl) {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Text(isAr ? "تحميل التحديث" : "Download Update")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(BrandTheme.onCopper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(BrandTheme.warmCopperGradient))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(BrandTheme.emerald.opacity(0.1))
        .overlay(alignment: .bottom) {
            Rectangle().fill(BrandTheme.emerald.opacity(0.3)).frame(height: 1)
        }
    }
}

struct ForcedUpdateOverlay: View {
    let release: AppReleaseInfo
    @ObservedObject private var languageStore = AppLanguageStore.shared
    private var isAr: Bool { languageStore.language == .arabic }

    var body: some View {
        ZStack {
            BrandTheme.ink.opacity(0.96).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(BrandTheme.copper)

                Text(isAr ? "تحديث مهم مطلوب للمتابعة" : "Critical Update Required")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(BrandTheme.cream)

                Text(
                    isAr
                        ? "هذا الإصدار قديم ويحتاج التحديث إلى \(release.latestVersion) لضمان الاستقرار والأمان."
                        : "Please update Duetoo to v\(release.latestVersion) to continue with critical stability fixes."
                )
                .font(.system(size: 14))
                .foregroundStyle(BrandTheme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

                let notes = release.releaseNotes(for: languageStore.language)
                if !notes.isEmpty {
                    Text(notes)
                        .font(.system(size: 12.5))
                        .foregroundStyle(BrandTheme.cream.opacity(0.9))
                        .padding(12)
                        .frame(maxWidth: 440)
                        .background(RoundedRectangle(cornerRadius: 12).fill(BrandTheme.cardSurface))
                }

                Button {
                    if let url = URL(string: release.downloadUrl) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Text(isAr ? "تحميل الإصدار \(release.latestVersion)" : "Download v\(release.latestVersion)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BrandTheme.onCopper)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(BrandTheme.warmCopperGradient))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(32)
        }
    }
}
