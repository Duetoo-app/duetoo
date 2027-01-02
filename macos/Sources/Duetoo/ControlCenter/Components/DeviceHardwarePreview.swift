import AppKit
import DuetooCore
import SwiftUI

/// Dynamic hardware bezel preview for the Devices Hub hero card.
///
/// Adapts its frame dimensions to the connected device's actual screen aspect
/// ratio and orientation, renders a live or cached screen thumbnail inside the
/// clipped inner screen, and triggers Reverse Cast when clicked.
struct DeviceHardwarePreview: View {
    let formFactor: DeviceFormFactor
    let metrics: DeviceBezelMetrics
    let isConnected: Bool
    let isLive: Bool
    let isReverseCasting: Bool
    let previewImage: NSImage?
    let onTapCast: () -> Void
    var onTapReconnect: (() -> Void)?

    @State private var isHovering = false

    private var isInteractive: Bool {
        isConnected || onTapReconnect != nil
    }

    var body: some View {
        Button {
            if isConnected {
                onTapCast()
            } else {
                onTapReconnect?()
            }
        } label: {
            ZStack {
                ambientGlow
                bezelChassis
                innerScreen
                if formFactor == .phone, metrics.isPortrait {
                    phoneTopNotch
                }
                if isConnected, isHovering {
                    hoverCastOverlay
                } else if !isConnected, onTapReconnect != nil {
                    standbyReconnectBadge
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.82), value: metrics)
            .frame(width: 204, height: 152, alignment: .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isInteractive)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) {
                isHovering = hovering
            }
            if isInteractive {
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
        }
    }

    private var standbyReconnectBadge: some View {
        VStack(spacing: 4) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isHovering ? BrandTheme.onCopper : BrandTheme.copper)
                .padding(9)
                .background(
                    Circle().fill(
                        isHovering
                            ? AnyShapeStyle(BrandTheme.warmCopperGradient)
                            : AnyShapeStyle(BrandTheme.cardSurface.opacity(0.92))
                    )
                )
                .overlay(
                    Circle().stroke(BrandTheme.copper.opacity(0.5), lineWidth: 1)
                )
        }
        .opacity(isHovering ? 1.0 : 0.85)
    }

    private var ambientGlow: some View {
        RoundedRectangle(cornerRadius: metrics.outerCornerRadius + 2, style: .continuous)
            .fill(
                BrandTheme.copper.opacity(
                    isConnected ? (isHovering ? 0.24 : 0.16) : 0.05
                )
            )
            .frame(width: metrics.outerWidth + 4, height: metrics.outerHeight + 4)
            .blur(radius: 14)
    }

    private var bezelChassis: some View {
        RoundedRectangle(cornerRadius: metrics.outerCornerRadius, style: .continuous)
            .fill(Color(hex: 0x0D0E11))
            .frame(width: metrics.outerWidth, height: metrics.outerHeight)
            .overlay(
                RoundedRectangle(cornerRadius: metrics.outerCornerRadius, style: .continuous)
                    .stroke(bezelRimGradient, lineWidth: isHovering && isConnected ? 1.7 : 1.35)
            )
    }

    private var bezelRimGradient: LinearGradient {
        LinearGradient(
            colors: [
                BrandTheme.sand.opacity(isConnected ? 0.68 : 0.25),
                BrandTheme.copper.opacity(isConnected ? 0.38 : 0.12),
                BrandTheme.sand.opacity(isConnected ? 0.48 : 0.18)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var innerScreen: some View {
        ZStack {
            if let previewImage {
                Image(nsImage: previewImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: metrics.screenWidth, height: metrics.screenHeight)

                if !isLive {
                    Color.black.opacity(0.48)
                    brandMark(sizeFactor: 0.24, opacity: 0.72)
                }
            } else {
                screenGradient
                brandMark(sizeFactor: 0.28, opacity: isConnected ? 1.0 : 0.45)
            }
        }
        .frame(width: metrics.screenWidth, height: metrics.screenHeight)
        .clipShape(
            RoundedRectangle(cornerRadius: metrics.innerCornerRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.innerCornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
        )
    }

    private var phoneTopNotch: some View {
        VStack {
            Capsule()
                .fill(Color.black.opacity(0.8))
                .frame(width: min(22, metrics.screenWidth * 0.32), height: 3.5)
                .padding(.top, metrics.bezelPadding + 4)
            Spacer()
        }
        .frame(width: metrics.outerWidth, height: metrics.outerHeight)
    }

    private var hoverCastOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: metrics.innerCornerRadius, style: .continuous)
                .fill(Color.black.opacity(0.48))

            HStack(spacing: 5) {
                Image(systemName: isReverseCasting ? "dot.radiowaves.left.and.right" : "play.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(isReverseCasting ? "Casting" : "Click to cast")
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(BrandTheme.cream)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color(hex: 0x17191E).opacity(0.92)))
            .overlay(
                Capsule()
                    .stroke(BrandTheme.copper.opacity(0.65), lineWidth: 1)
            )
        }
        .frame(width: metrics.screenWidth, height: metrics.screenHeight)
    }

    private var screenGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(hex: 0x1D1915).opacity(isConnected ? 0.95 : 0.65),
                Color(hex: 0x101114),
                Color(hex: 0x241A12).opacity(isConnected ? 0.85 : 0.45)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    @ViewBuilder
    private func brandMark(sizeFactor: CGFloat, opacity: Double) -> some View {
        let markWidth = max(24, min(46, metrics.screenWidth * sizeFactor))
        let markHeight = markWidth * 0.74
        if let mark = BrandAssets.loadMark() {
            Image(nsImage: mark)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: markWidth, height: markHeight)
                .opacity(opacity)
                .shadow(
                    color: BrandTheme.copper.opacity(isConnected ? 0.35 : 0),
                    radius: 8
                )
        } else {
            Image(systemName: formFactor == .phone ? "iphone" : "ipad.landscape")
                .font(.system(size: markWidth * 0.65, weight: .light))
                .foregroundStyle(BrandTheme.copperGradient)
                .opacity(opacity)
        }
    }
}
