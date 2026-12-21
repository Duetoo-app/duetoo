import DuetooCore
import SwiftUI

/// Elevated `#17191E` bento card with 1px hairline border matching the Duetoo Control Center.
struct BentoFeatureCard<Content: View>: View {
    let icon: String?
    let title: String
    let subtitle: String
    let footerNote: String?
    let toggleBinding: Binding<Bool>?
    let isDisabled: Bool
    @ViewBuilder let extraContent: () -> Content

    init(
        icon: String? = nil,
        title: String,
        subtitle: String,
        footerNote: String? = nil,
        isOn: Binding<Bool>? = nil,
        isDisabled: Bool = false,
        @ViewBuilder extraContent: @escaping () -> Content = { EmptyView() }
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.footerNote = footerNote
        self.toggleBinding = isOn
        self.isDisabled = isDisabled
        self.extraContent = extraContent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(BrandTheme.muted)
                        .frame(width: 18)
                }

                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if let toggleBinding {
                    Toggle("", isOn: toggleBinding)
                        .labelsHidden()
                        .toggleStyle(CopperToggleStyle())
                        .disabled(isDisabled)
                        .opacity(isDisabled ? 0.45 : 1.0)
                }
            }

            extraContent()

            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(BrandTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)

            if let footerNote {
                Spacer(minLength: 2)
                Text(footerNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(BrandTheme.muted.opacity(0.85))
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 114, alignment: .topLeading)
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

struct DisplayModeSegmentedControl: View {
    let mode: DisplayMode
    let isDisabled: Bool
    let onSelect: (DisplayMode) -> Void

    var body: some View {
        HStack(spacing: 4) {
            segmentButton(
                title: "[1→2] Extend",
                selected: mode == .extend
            ) {
                onSelect(.extend)
            }
            segmentButton(
                title: "[1→1] Mirror",
                selected: mode == .mirror
            ) {
                onSelect(.mirror)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(Color.black.opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
        .opacity(isDisabled ? 0.5 : 1.0)
        .disabled(isDisabled)
    }

    private func segmentButton(
        title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? BrandTheme.onCopper : BrandTheme.muted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(
                            selected
                                ? AnyShapeStyle(BrandTheme.warmCopperGradient)
                                : AnyShapeStyle(Color.clear)
                        )
                )
        }
        .buttonStyle(.plain)
    }
}
