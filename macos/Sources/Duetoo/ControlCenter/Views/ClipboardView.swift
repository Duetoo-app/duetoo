import DuetooCore
import SwiftUI

struct ClipboardView: View {
    @ObservedObject var store: ControlCenterStore
    @ObservedObject private var languageStore = AppLanguageStore.shared

    private var copy: ControlCenterCopy { languageStore.controlCenterCopy }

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
                    BentoFeatureCard(
                        icon: "pause.circle",
                        title: copy.pauseClipboardTitle,
                        subtitle: copy.pauseClipboardSubtitle,
                        isOn: Binding(
                            get: { store.clipboardPaused },
                            set: { store.setClipboardPaused($0) }
                        )
                    )

                    Text(copy.perDeviceClipboardHeader)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(BrandTheme.cream)
                        .padding(.top, 4)

                    if store.deviceRows.isEmpty {
                        emptyState
                    } else {
                        ForEach(store.deviceRows, id: \.deviceId) { row in
                            deviceClipboardCard(row)
                        }
                    }
                }
                .padding(24)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(copy.clipboardTitle)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            Text(copy.clipboardSubtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(BrandTheme.muted)
        }
    }

    private var emptyState: some View {
        Text(copy.clipboardEmptyState)
            .font(.system(size: 12.5))
            .foregroundStyle(BrandTheme.muted)
            .frame(maxWidth: .infinity, minHeight: 120)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(BrandTheme.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(BrandTheme.hairline, lineWidth: 1)
            )
    }

    private func deviceClipboardCard(_ row: DeviceRow) -> some View {
        let currentMode = store.clipboardModes[row.deviceId] ?? .off
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(row.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                Spacer()
                Text(row.status.label)
                    .font(.system(size: 11.5))
                    .foregroundStyle(row.status == .connected ? BrandTheme.emerald : BrandTheme.muted)
            }

            HStack(spacing: 6) {
                ForEach(ClipboardMode.allCases, id: \.rawValue) { mode in
                    clipboardModePill(mode: mode, selected: currentMode == mode, for: row.deviceId)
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

    private func clipboardModePill(
        mode: ClipboardMode,
        selected: Bool,
        for deviceId: Data
    ) -> some View {
        Button {
            store.setClipboardMode(mode, for: deviceId)
        } label: {
            Text(mode.label)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(
                            selected
                                ? AnyShapeStyle(BrandTheme.warmCopperGradient)
                                : AnyShapeStyle(Color.black.opacity(0.28))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(selected ? Color.clear : BrandTheme.hairline, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}
