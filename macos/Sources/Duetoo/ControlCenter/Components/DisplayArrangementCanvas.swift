import DuetooCore
import SwiftUI

struct DisplayArrangementCanvas: View {
    let hostDisplay: ControlCenterHostDisplay
    var externalDisplays: [ControlCenterExternalDisplay] = []
    let connectedDisplays: [ControlCenterConnectedDisplay]
    let isStreaming: Bool
    var physicalAnchorsProvider: () -> [DisplayArrangementGeometry.Anchor] = { [] }
    var deviceBoundsProvider: (Data) -> DisplayArrangementGeometry.Rect? = { _ in nil }
    let onSelectDevice: (Data) -> Void
    var onMoveDisplay: (
        Data,
        Int32,
        Int32,
        DisplayArrangementGeometry.SavedPlacement?
    ) -> Void = { _, _, _, _ in }
    let onToggleStreaming: () -> Void
    let onPairNewDevice: () -> Void

    @State private var activeSnapEdge: DisplayArrangementGeometry.SnapEdge?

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

                if let edge = activeSnapEdge {
                    DisplayArrangementSnapGhost(edge: edge, compact: connectedDisplays.count > 1)
                        .transition(.opacity)
                }

                if !connectedDisplays.isEmpty {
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

            // Spatial real-bounds layout when an Extend display is active; otherwise horizontal row
            arrangementContent
                .padding(.top, 48)
                .padding(.bottom, 18)
                .padding(.horizontal, 26)
        }
        .frame(maxWidth: .infinity, minHeight: 270, maxHeight: 300)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(BrandTheme.hairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var arrangementContent: some View {
        let anchors = physicalAnchorsProvider()
        let hasExtend = connectedDisplays.contains { $0.modeBadge == "Extend" }
        if hasExtend && !anchors.isEmpty {
            DisplayArrangementSpatialStage(
                hostDisplay: hostDisplay,
                externalDisplays: externalDisplays,
                connectedDisplays: connectedDisplays,
                anchors: anchors,
                deviceBoundsProvider: deviceBoundsProvider,
                onSelectDevice: { deviceId in
                    withAnimation(.easeInOut(duration: 0.16)) {
                        onSelectDevice(deviceId)
                    }
                },
                onSnapEdgeChanged: { edge in
                    activeSnapEdge = edge
                },
                onMoveDisplay: onMoveDisplay
            )
        } else {
            arrangementRow
        }
    }

    private var arrangementRow: some View {
        let totalCount = 1 + externalDisplays.count + connectedDisplays.count
        let isMultiDisplay = totalCount > 2

        return GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    Spacer(minLength: 12)

                    macDisplayTile

                    if !externalDisplays.isEmpty {
                        HStack(spacing: 14) {
                            ForEach(externalDisplays) { external in
                                externalDisplayTile(external, compact: isMultiDisplay)
                            }
                        }
                        .padding(.leading, 14)
                    }

                    copperLinkBridge(
                        active: !connectedDisplays.isEmpty,
                        compact: isMultiDisplay
                    )
                    .padding(.horizontal, isMultiDisplay ? 2 : 4)
                    .offset(y: -14)

                    if connectedDisplays.isEmpty {
                        waitingDisplayTile
                    } else {
                        HStack(spacing: 14) {
                            ForEach(connectedDisplays) { display in
                                tabletDisplayTile(display, compact: isMultiDisplay)
                            }
                        }
                    }

                    Spacer(minLength: 12)
                }
                .padding(.vertical, 10)
                .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
            }
        }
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

    private func externalDisplayTile(
        _ display: ControlCenterExternalDisplay,
        compact: Bool
    ) -> some View {
        DisplayArrangementExternalTile(display: display, compact: compact)
    }

    private func tabletDisplayTile(
        _ display: ControlCenterConnectedDisplay,
        compact: Bool
    ) -> some View {
        let isExtend = display.modeBadge == "Extend"
        return DisplayArrangementInteractiveTile(
            display: display,
            compact: compact,
            isDraggable: isExtend,
            onSelect: {
                withAnimation(.easeInOut(duration: 0.16)) {
                    onSelectDevice(display.deviceId)
                }
            },
            onDragChanged: { translation in
                guard let snap = computeSnap(for: display.deviceId, translation: translation) else {
                    activeSnapEdge = nil
                    return
                }
                activeSnapEdge = snap.result.edge
            },
            onDragEnded: { translation in
                activeSnapEdge = nil
                guard let snap = computeSnap(for: display.deviceId, translation: translation) else {
                    return
                }
                let saved = DisplayArrangementGeometry.makeSavedPlacement(
                    snapped: snap.result,
                    anchors: snap.anchors
                )
                onMoveDisplay(
                    display.deviceId,
                    snap.result.originX,
                    snap.result.originY,
                    saved
                )
            }
        )
    }

    private func computeSnap(
        for deviceId: Data,
        translation: CGSize
    ) -> (
        result: DisplayArrangementGeometry.SnapResult,
        anchors: [DisplayArrangementGeometry.Anchor]
    )? {
        let anchors = physicalAnchorsProvider()
        guard !anchors.isEmpty else { return nil }
        let current = deviceBoundsProvider(deviceId)
            ?? DisplayArrangementGeometry.Rect(
                x: anchors.map(\.rect.maxX).max() ?? 1512,
                y: 0,
                width: 1150,
                height: 760
            )
        // Approximate 1pt drag ≈ 10 real display pixels for responsive edge snapping.
        let scale: Double = 10.0
        let target = DisplayArrangementGeometry.Point(
            x: current.x + Double(translation.width) * scale,
            y: current.y + Double(translation.height) * scale
        )
        guard let result = DisplayArrangementGeometry.snap(
            movingSize: .init(width: current.width, height: current.height),
            targetOrigin: target,
            anchors: anchors
        ) else { return nil }
        return (result, anchors)
    }

    private var waitingDisplayTile: some View {
        DisplayArrangementWaitingTile(onPairNewDevice: onPairNewDevice)
    }

    private func copperLinkBridge(active: Bool, compact: Bool = false) -> some View {
        ZStack {
            if active {
                Ellipse()
                    .fill(BrandTheme.copper.opacity(0.32))
                    .frame(width: compact ? 64 : 108, height: 34)
                    .blur(radius: 12)
            }

            HStack(spacing: compact ? 6 : 10) {
                Image(systemName: "arrow.left").font(.system(size: compact ? 10 : 11, weight: .semibold))
                Image(systemName: "link").font(.system(size: compact ? 11.5 : 13, weight: .bold))
                Image(systemName: "arrow.right").font(.system(size: compact ? 10 : 11, weight: .semibold))
            }
            .foregroundStyle(active ? BrandTheme.sand : BrandTheme.muted.opacity(0.5))
            .padding(.horizontal, compact ? 9 : 14)
            .padding(.vertical, compact ? 6 : 7)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(active ? Color(hex: 0x2A1F16).opacity(0.9) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(active ? BrandTheme.copper.opacity(0.55) : BrandTheme.hairline, lineWidth: 1)
            )
        }
        .frame(width: compact ? 74 : 116)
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

struct DisplayArrangementSpecPill: View {
    let text: String
    var isHighlighted: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(isHighlighted ? BrandTheme.sand : BrandTheme.muted)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(
                    isHighlighted
                        ? Color(hex: 0x2A1F16).opacity(0.75)
                        : Color.white.opacity(0.05)
                )
            )
            .overlay(
                Capsule().stroke(
                    isHighlighted ? BrandTheme.copper.opacity(0.45) : BrandTheme.hairline,
                    lineWidth: 1
                )
            )
    }
}
