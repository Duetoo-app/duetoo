import AppKit
import DuetooCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: ControlCenterStore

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
            Text("Settings")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            Text("Stream quality, permissions, diagnostics, and host preferences")
                .font(.system(size: 12.5))
                .foregroundStyle(BrandTheme.muted)
        }
    }

    private var qualityPresetCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Stream Quality Preset")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            Text("Applies on next stream start. Sharp targets native HiDPI up to 3840px at 60 FPS.")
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
                    Text("Auto-start display on connect")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                    Text("Automatically launch a virtual display when a device connects or reconnects")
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
                    Text("Latency Probe (Diagnostics)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                    Text("Measure end-to-end stream latency for QA and diagnostics")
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
                    Text("macOS Permissions")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                    Text(
                        HostSupport.checkPermissions()
                            ? "Screen Recording & Accessibility granted"
                            : "Screen Recording or Accessibility permission needed"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(
                        HostSupport.checkPermissions() ? BrandTheme.emerald : BrandTheme.sand
                    )
                }
                Spacer()
                HStack(spacing: 8) {
                    Button("Welcome Guide") {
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

                    Button("Setup Permissions") {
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
                Text("Host Endpoint")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                Text(
                    store.localIPAddress.map { "\($0):7100" } ?? "Listening on port 7100"
                )
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(BrandTheme.muted)
            }

            Spacer()

            HStack(spacing: 10) {
                Button("About Duetoo") { store.showAbout() }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.07))
                    )
                    .buttonStyle(.plain)

                Button("Quit Duetoo") { store.quitApp() }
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
