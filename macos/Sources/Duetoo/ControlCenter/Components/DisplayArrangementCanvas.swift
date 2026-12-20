import DuetooCore
import SwiftUI

struct DisplayArrangementCanvas: View {
    let hostDisplay: ControlCenterHostDisplay
    let connectedDisplay: ControlCenterConnectedDisplay?
    let isStreaming: Bool
    let onToggleStreaming: () -> Void
    let onPairNewDevice: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 16)
                .fill(BrandTheme.canvasSurface)

            subtleGridBackground
                .clipShape(RoundedRectangle(cornerRadius: 16))

            // Dashed arrangement inner frame with grip dot clusters
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    Color.white.opacity(0.09),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )
                .padding(.top, 46)
                .padding(.bottom, 22)
                .padding(.horizontal, 24)

            gripMarkers

            HStack {
                Text("Display Arrangement")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)

                Spacer()

                if connectedDisplay != nil {
                    Button(action: onToggleStreaming) {
                        HStack(spacing: 5) {
                            Image(systemName: isStreaming ? "stop.fill" : "play.fill")
                                .font(.system(size: 9))
                            Text(isStreaming ? "Stop Stream" : "Start Stream")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(isStreaming ? BrandTheme.cream : BrandTheme.onCopper)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(
                                isStreaming
                                    ? AnyShapeStyle(Color.white.opacity(0.1))
                                    : AnyShapeStyle(BrandTheme.warmCopperGradient)
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            // Center Display Pair
            HStack(spacing: 0) {
                Spacer(minLength: 16)

                macDisplayTile

                copperLinkBridge(active: connectedDisplay != nil)
                    .padding(.horizontal, 4)
                    .offset(y: -14)

                if let connectedDisplay {
                    tabletDisplayTile(connectedDisplay)
                } else {
                    waitingDisplayTile
                }

                Spacer(minLength: 16)
            }
            .padding(.top, 54)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, minHeight: 270, maxHeight: 300)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }

    private var subtleGridBackground: some View {
        Canvas { context, size in
            let spacing: CGFloat = 24
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += spacing
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
            context.stroke(path, with: .color(.white.opacity(0.03)), lineWidth: 1)
        }
    }

    private var gripMarkers: some View {
        ZStack {
            VStack {
                dotCluster(horizontal: true)
                    .padding(.top, 26)
                Spacer()
                dotCluster(horizontal: true)
                    .padding(.bottom, 8)
            }
            HStack {
                dotCluster(horizontal: false)
                    .padding(.leading, 9)
                Spacer()
                dotCluster(horizontal: false)
                    .padding(.trailing, 9)
            }
            .padding(.top, 20)
        }
    }

    private func dotCluster(horizontal: Bool) -> some View {
        let rows = horizontal ? 2 : 4
        let cols = horizontal ? 4 : 2
        return VStack(spacing: 2.5) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 2.5) {
                    ForEach(0..<cols, id: \.self) { _ in
                        Circle()
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 2.2, height: 2.2)
                    }
                }
            }
        }
    }

    private var macDisplayTile: some View {
        DisplayArrangementMacTile(hostDisplay: hostDisplay)
    }

    private func tabletDisplayTile(_ display: ControlCenterConnectedDisplay) -> some View {
        DisplayArrangementTabletTile(display: display)
    }

    private var waitingDisplayTile: some View {
        DisplayArrangementWaitingTile(onPairNewDevice: onPairNewDevice)
    }

    private func copperLinkBridge(active: Bool) -> some View {
        ZStack {
            if active {
                Ellipse()
                    .fill(BrandTheme.copper.opacity(0.32))
                    .frame(width: 108, height: 34)
                    .blur(radius: 12)
            }

            HStack(spacing: 10) {
                Image(systemName: "arrow.left").font(.system(size: 11, weight: .semibold))
                Image(systemName: "link").font(.system(size: 13, weight: .bold))
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(active ? BrandTheme.sand : BrandTheme.muted.opacity(0.5))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(active ? Color(hex: 0x2A1F16).opacity(0.9) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(active ? BrandTheme.copper.opacity(0.55) : BrandTheme.hairline, lineWidth: 1)
            )
        }
        .frame(width: 116)
    }
}

private struct DisplayArrangementMacTile: View {
    let hostDisplay: ControlCenterHostDisplay

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x26211D), Color(hex: 0x16171C)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1.5)
                        )

                    VStack(spacing: 4) {
                        Text("[1]")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(BrandTheme.copperGradient)
                        Text(hostDisplay.title)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(BrandTheme.cream)
                    }

                    VStack {
                        HStack { Spacer(); DisplayArrangementBadge(text: hostDisplay.badge) }
                        Spacer()
                    }
                    .padding(8)
                }
                .frame(width: 196, height: 124)

                RoundedRectangle(cornerRadius: 3)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x6F747D), Color(hex: 0x454952)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 224, height: 7)
            }

            DisplayArrangementSpecPill(text: hostDisplay.specPill)
        }
    }
}

private struct DisplayArrangementTabletTile: View {
    let display: ControlCenterConnectedDisplay

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11)
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x26201B), Color(hex: 0x14161B)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1.5)
                    )

                VStack(spacing: 4) {
                    Text("[2]")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(BrandTheme.copperGradient)
                    Text(display.modeTitle)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(BrandTheme.cream)
                }

                VStack {
                    HStack { Spacer(); DisplayArrangementBadge(text: display.modeBadge) }
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 196, height: 128)

            DisplayArrangementSpecPill(text: display.specPill)
        }
    }
}

private struct DisplayArrangementWaitingTile: View {
    let onPairNewDevice: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11)
                    .fill(Color.white.opacity(0.02))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(
                                BrandTheme.copper.opacity(0.28),
                                style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])
                            )
                    )

                VStack(spacing: 8) {
                    Image(systemName: "ipad.landscape")
                        .font(.system(size: 20))
                        .foregroundStyle(BrandTheme.muted)
                    Text("Waiting for device…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(BrandTheme.cream.opacity(0.85))
                    Button("Pair New Device", action: onPairNewDevice)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(BrandTheme.onCopper)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BrandTheme.warmCopperGradient))
                        .buttonStyle(.plain)
                }
            }
            .frame(width: 196, height: 128)

            DisplayArrangementSpecPill(text: "No extended display")
        }
    }
}

private struct DisplayArrangementBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(BrandTheme.sand)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color(hex: 0x2A1F16).opacity(0.85)))
            .overlay(Capsule().stroke(BrandTheme.copper.opacity(0.4), lineWidth: 1))
    }
}

private struct DisplayArrangementSpecPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(BrandTheme.muted)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.05)))
            .overlay(Capsule().stroke(BrandTheme.hairline, lineWidth: 1))
    }
}
