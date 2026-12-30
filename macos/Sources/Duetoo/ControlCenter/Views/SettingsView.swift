import AppKit
import DuetooCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: ControlCenterStore
    @ObservedObject private var languageStore = AppLanguageStore.shared
    @ObservedObject private var analytics = PostHogClient.shared

    private var ccCopy: ControlCenterCopy { languageStore.controlCenterCopy }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 16)

            Rectangle()
                .fill(BrandTheme.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LicenseManagementCard()
                    qualityPresetCard
                    diagnosticsAndSecurityCard
                    hostInfoCard
                }
                .padding(24)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ccCopy.settingsTitle)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            Text(ccCopy.settingsSubtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(BrandTheme.muted)
        }
    }

    private var qualityPresetCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ccCopy.qualityPresetTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            Text(ccCopy.qualityPresetSubtitle)
                .font(.system(size: 12))
                .foregroundStyle(BrandTheme.muted)

            HStack(spacing: 8) {
                ForEach(QualityPreset.allCases, id: \.rawValue) { preset in
                    let selected = store.qualityPreset == preset
                    Button {
                        store.setQualityPreset(preset)
                    } label: {
                        VStack(spacing: 3) {
                            Text(preset.menuTitle)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("\(preset.fps) FPS · up to \(preset.longEdgeCap)px")
                                .font(.system(size: 10.5))
                                .opacity(0.85)
                        }
                        .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.cream)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(
                                    selected
                                        ? AnyShapeStyle(BrandTheme.warmCopperGradient)
                                        : AnyShapeStyle(Color.black.opacity(0.28))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(selected ? Color.clear : BrandTheme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }

    private var diagnosticsAndSecurityCard: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ccCopy.autoStartDisplayTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                    Text(ccCopy.autoStartDisplaySubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(BrandTheme.muted)
                }
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { store.autoStartDisplayOnConnect },
                        set: { store.setAutoStartDisplayOnConnect($0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(CopperToggleStyle())
            }

            Rectangle().fill(BrandTheme.hairline).frame(height: 1)

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ccCopy.latencyProbeTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                    Text(ccCopy.latencyProbeSubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(BrandTheme.muted)
                }
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { store.latencyProbeEnabled },
                        set: { _ in store.toggleLatencyProbe() }
                    )
                )
                .labelsHidden()
                .toggleStyle(CopperToggleStyle())
            }

            Rectangle().fill(BrandTheme.hairline).frame(height: 1)

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ccCopy.macPermissionsTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                    Text(
                        HostSupport.checkPermissions()
                            ? ccCopy.macPermissionsGranted
                            : ccCopy.macPermissionsNeeded
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(
                        HostSupport.checkPermissions() ? BrandTheme.emerald : BrandTheme.sand
                    )
                }
                Spacer()
                HStack(spacing: 8) {
                    Button(languageStore.copy.welcomeGuideButton) {
                        store.openOnboardingGuide()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.08))
                    )
                    .buttonStyle(.plain)

                    Button(languageStore.copy.setupPermissionsButton) {
                        store.openPermissionsGuide()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.08))
                    )
                    .buttonStyle(.plain)
                }
            }

            Rectangle().fill(BrandTheme.hairline).frame(height: 1)

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(languageStore.copy.languageSettingTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                    Text(languageStore.copy.languageSettingSubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(BrandTheme.muted)
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(AppLanguage.allCases, id: \.rawValue) { lang in
                        let selected = languageStore.language == lang
                        Button(lang.displayName) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                languageStore.language = lang
                            }
                        }
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.cream)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(selected ? BrandTheme.copper : Color.clear)
                        )
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
            }

            Rectangle().fill(BrandTheme.hairline).frame(height: 1)

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        languageStore.language == .arabic
                            ? "مشاركة إحصائيات الاستخدام المجهولة"
                            : "Share anonymous usage diagnostics"
                    )
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                    Text(
                        languageStore.language == .arabic
                            ? "يساعدنا على تحسين Duetoo بدون أي بيانات شخصية أو محتوى شاشة"
                            : "Helps improve Duetoo via PostHog — never collects personal data or screen content"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(BrandTheme.muted)
                }
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { analytics.isEnabled },
                        set: { analytics.isEnabled = $0 }
                    )
                )
                .labelsHidden()
                .toggleStyle(CopperToggleStyle())
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }

    private var hostInfoCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(ccCopy.hostEndpointTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                Text(
                    store.localIPAddress.map { "\($0):7100" } ?? ccCopy.listeningPortFallback
                )
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(BrandTheme.muted)
            }

            Spacer()

            HStack(spacing: 10) {
                Button(languageStore.language == .arabic ? "فحص التحديثات" : "Check Updates") {
                    Task { await AppUpdateStore.shared.checkForUpdates() }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(BrandTheme.cream)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
                .buttonStyle(.plain)

                Button(languageStore.language == .arabic ? "تصدير السجل" : "Export Logs") {
                    _ = AppUpdateStore.shared.exportDiagnosticLogs()
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(BrandTheme.cream)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
                .buttonStyle(.plain)

                Button(ccCopy.aboutDuetooButton) { store.showAbout() }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.07))
                    )
                    .buttonStyle(.plain)

                Button(ccCopy.quitDuetooButton) { store.quitApp() }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.red.opacity(0.12))
                    )
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }
}
