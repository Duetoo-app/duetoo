import DuetooCore
import SwiftUI

struct DevicesEmptyStateCard: View {
    let copy: ControlCenterCopy
    let onShowQrCode: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "laptopcomputer.and.ipad")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(BrandTheme.copperGradient)

            Text(copy.noPairedDevicesTitle)
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(BrandTheme.cream)

            Text(copy.noPairedDevicesBody)
                .font(.system(size: 12.5))
                .foregroundStyle(BrandTheme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            Button(action: onShowQrCode) {
                Label(copy.showQrCodeButton, systemImage: "qrcode")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(BrandTheme.cream)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(BrandTheme.inkRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(BrandTheme.hairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, minHeight: 260)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(BrandTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }
}
