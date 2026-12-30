import SwiftUI

/// Warm cream-to-copper toggle switch matching the Duetoo Control Center design system.
struct CopperToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                configuration.isOn.toggle()
            }
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(
                        configuration.isOn
                            ? AnyShapeStyle(BrandTheme.warmCopperGradient)
                            : AnyShapeStyle(Color.white.opacity(0.12))
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                configuration.isOn
                                    ? BrandTheme.cream.opacity(0.25)
                                    : BrandTheme.hairline,
                                lineWidth: 1
                            )
                    )
                    .frame(width: 44, height: 24)
                    .shadow(
                        color: configuration.isOn
                            ? BrandTheme.copper.opacity(0.32)
                            : .clear,
                        radius: 6,
                        x: 0,
                        y: 1
                    )

                Circle()
                    .fill(BrandTheme.cream)
                    .frame(width: 18, height: 18)
                    .shadow(color: .black.opacity(0.35), radius: 2, x: 0, y: 1)
                    .padding(3)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
    }
}
