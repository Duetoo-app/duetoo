import DuetooCore
import SwiftUI

struct TelemetryStatusPill: View {
    let telemetry: ControlCenterTelemetry

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(telemetry.isConnected ? BrandTheme.emerald : BrandTheme.muted.opacity(0.6))
                .frame(width: 7, height: 7)
                .shadow(
                    color: telemetry.isConnected ? BrandTheme.emerald.opacity(0.65) : .clear,
                    radius: 4
                )

            Text(telemetry.text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(
                    telemetry.isConnected ? BrandTheme.cream : BrandTheme.muted
                )
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(
                    telemetry.isConnected
                        ? Color(hex: 0x1E1914)
                        : BrandTheme.cardSurface
                )
        )
        .overlay(
            Capsule()
                .stroke(
                    telemetry.isConnected
                        ? BrandTheme.copper.opacity(0.42)
                        : BrandTheme.hairline,
                    lineWidth: 1
                )
        )
    }
}
