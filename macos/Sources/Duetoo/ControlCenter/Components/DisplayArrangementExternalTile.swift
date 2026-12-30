import DuetooCore
import SwiftUI

/// Read-only minimalist desktop monitor tile representing a connected physical
/// external display (HDMI / DisplayPort / USB-C) in the display arrangement canvas.
struct DisplayArrangementExternalTile: View {
    let display: ControlCenterExternalDisplay
    let compact: Bool

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x1E2128), Color(hex: 0x14161B)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1.2)
                        )

                    VStack(spacing: 3) {
                        Text("[\(display.displayIndex)]")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(BrandTheme.cream.opacity(0.75))
                        Text(display.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(BrandTheme.cream.opacity(0.82))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.horizontal, 12)
                    }
                    .padding(.top, 8)

                    VStack {
                        HStack {
                            Spacer()
                            Text(display.badge)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(BrandTheme.muted)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Color.white.opacity(0.06)))
                                .overlay(Capsule().stroke(BrandTheme.hairline, lineWidth: 1))
                        }
                        Spacer()
                    }
                    .padding(7)
                }
                .frame(width: compact ? 184 : 196, height: 112)

                // Minimalist monitor neck & stand base
                Rectangle()
                    .fill(Color(hex: 0x3E424C))
                    .frame(width: 22, height: 11)

                RoundedRectangle(cornerRadius: 2)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x5B606B), Color(hex: 0x383C45)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 72, height: 5)
            }

            DisplayArrangementSpecPill(text: display.specPill)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(display.name), External Display, \(display.specPill)")
    }
}
