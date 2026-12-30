import DuetooCore
import SwiftUI

/// Renders physical displays and connected Duetoo displays at their real
/// CoreGraphics coordinates scaled to fit inside `DisplayArrangementCanvas`,
/// with 1:1 drag-and-drop and a live dashed copper drop-target preview.
struct DisplayArrangementSpatialStage: View {
    let hostDisplay: ControlCenterHostDisplay
    let externalDisplays: [ControlCenterExternalDisplay]
    let connectedDisplays: [ControlCenterConnectedDisplay]
    let anchors: [DisplayArrangementGeometry.Anchor]
    let deviceBoundsProvider: (Data) -> DisplayArrangementGeometry.Rect?
    let onSelectDevice: (Data) -> Void
    let onSnapEdgeChanged: (DisplayArrangementGeometry.SnapEdge?) -> Void
    let onMoveDisplay: (
        Data,
        Int32,
        Int32,
        DisplayArrangementGeometry.SavedPlacement?
    ) -> Void

    @State private var draggingDeviceId: Data?
    @State private var dragOffset: CGSize = .zero
    @State private var activeSnap: (
        result: DisplayArrangementGeometry.SnapResult,
        movingSize: DisplayArrangementGeometry.Size
    )?

    var body: some View {
        GeometryReader { proxy in
            let layout = computeLayout(canvasSize: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(layout.physicalItems) { item in
                    spatialPhysicalTile(item: item, rect: layout.transform.toCanvas(item.rect))
                }

                if let snap = activeSnap {
                    let ghostRect = DisplayArrangementGeometry.Rect(
                        x: Double(snap.result.originX),
                        y: Double(snap.result.originY),
                        width: snap.movingSize.width,
                        height: snap.movingSize.height
                    )
                    let canvasGhost = layout.transform.toCanvas(ghostRect)
                    RoundedRectangle(cornerRadius: 10)
                        .fill(BrandTheme.copper.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(
                                    BrandTheme.copper,
                                    style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                                )
                        )
                        .frame(width: canvasGhost.width, height: canvasGhost.height)
                        .position(x: canvasGhost.midX, y: canvasGhost.midY)
                        .allowsHitTesting(false)
                }

                ForEach(layout.duetooItems) { item in
                    let canvasRect = layout.transform.toCanvas(item.rect)
                    spatialDuetooTile(
                        item: item,
                        rect: canvasRect,
                        scale: layout.transform.scale
                    )
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    private func spatialPhysicalTile(
        item: PhysicalTileItem,
        rect: DisplayArrangementGeometry.Rect
    ) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(
                    LinearGradient(
                        colors: item.isBuiltIn
                            ? [Color(hex: 0x26211D), Color(hex: 0x16171C)]
                            : [Color(hex: 0x1E2128), Color(hex: 0x13151A)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(
                            item.isBuiltIn ? Color.white.opacity(0.22) : Color.white.opacity(0.12),
                            lineWidth: 1.2
                        )
                )

            VStack(spacing: 2) {
                Text("[\(item.displayIndex)]")
                    .font(.system(size: rect.height < 64 ? 10 : 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(item.isBuiltIn ? BrandTheme.sand : BrandTheme.muted)
                Text(item.title)
                    .font(.system(size: rect.height < 64 ? 9.5 : 11, weight: .medium))
                    .foregroundStyle(BrandTheme.cream.opacity(item.isBuiltIn ? 0.92 : 0.78))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 6)
                if rect.height >= 58 {
                    Text(item.badge)
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(BrandTheme.muted)
                        .lineLimit(1)
                }
            }
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    private func spatialDuetooTile(
        item: DuetooTileItem,
        rect: DisplayArrangementGeometry.Rect,
        scale: Double
    ) -> some View {
        let isDragging = draggingDeviceId == item.display.deviceId
        let isExtend = item.display.modeBadge == "Extend"
        let glowColor: Color = isDragging
            ? BrandTheme.copper.opacity(0.45)
            : (item.display.isSelected ? BrandTheme.copper.opacity(0.28) : .clear)
        return duetooTileCard(item: item, rect: rect, isDragging: isDragging, isExtend: isExtend)
            .frame(width: rect.width, height: rect.height)
            .scaleEffect(isDragging ? 1.03 : 1.0)
            .shadow(color: glowColor, radius: isDragging ? 14 : 8)
            .position(
                x: rect.midX + (isDragging ? dragOffset.width : 0),
                y: rect.midY + (isDragging ? dragOffset.height : 0)
            )
            .zIndex(isDragging ? 20 : 5)
            .contentShape(Rectangle())
            .onTapGesture { onSelectDevice(item.display.deviceId) }
            .gesture(isExtend ? makeDragGesture(item: item, scale: scale) : nil)
    }

    private func duetooTileCard(
        item: DuetooTileItem,
        rect: DisplayArrangementGeometry.Rect,
        isDragging: Bool,
        isExtend: Bool
    ) -> some View {
        let highlighted = item.display.isSelected || isDragging
        return ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(
                    LinearGradient(
                        colors: highlighted
                            ? [Color(hex: 0x2C231A), Color(hex: 0x16171C)]
                            : [Color(hex: 0x221E1B), Color(hex: 0x14161B)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(
                            highlighted ? BrandTheme.copper : Color.white.opacity(0.18),
                            lineWidth: highlighted ? 1.8 : 1.2
                        )
                )

            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    if item.display.isStreaming {
                        Circle().fill(BrandTheme.emerald).frame(width: 5, height: 5)
                    }
                    Text("[\(item.display.displayIndex)]")
                        .font(.system(size: rect.height < 64 ? 10 : 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(BrandTheme.copperGradient)
                }
                Text(item.display.deviceName)
                    .font(.system(size: rect.height < 64 ? 9.5 : 11, weight: .semibold))
                    .foregroundStyle(BrandTheme.cream)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 6)
                if rect.height >= 58 {
                    Text(isExtend ? "Extend · Drag" : "\(item.display.modeBadge) · Fixed")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(BrandTheme.sand.opacity(0.9))
                        .lineLimit(1)
                }
            }
        }
    }

    private func snapResult(
        for item: DuetooTileItem,
        translation: CGSize,
        scale: Double
    ) -> (DisplayArrangementGeometry.SnapResult, DisplayArrangementGeometry.Size)? {
        let safeScale = max(scale, 0.0001)
        let target = DisplayArrangementGeometry.Point(
            x: item.rect.x + Double(translation.width) / safeScale,
            y: item.rect.y + Double(translation.height) / safeScale
        )
        let movingSize = DisplayArrangementGeometry.Size(width: item.rect.width, height: item.rect.height)
        guard let snap = DisplayArrangementGeometry.snap(
            movingSize: movingSize,
            targetOrigin: target,
            anchors: anchors
        ) else { return nil }
        return (snap, movingSize)
    }

    private func makeDragGesture(item: DuetooTileItem, scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if draggingDeviceId != item.display.deviceId {
                    draggingDeviceId = item.display.deviceId
                    onSelectDevice(item.display.deviceId)
                }
                dragOffset = value.translation
                if let (snap, size) = snapResult(for: item, translation: value.translation, scale: scale) {
                    activeSnap = (snap, size)
                    onSnapEdgeChanged(snap.edge)
                } else {
                    activeSnap = nil
                    onSnapEdgeChanged(nil)
                }
            }
            .onEnded { value in
                let snapped = snapResult(for: item, translation: value.translation, scale: scale)?.0
                draggingDeviceId = nil
                dragOffset = .zero
                activeSnap = nil
                onSnapEdgeChanged(nil)
                guard let snapped else { return }
                let saved = DisplayArrangementGeometry.makeSavedPlacement(snapped: snapped, anchors: anchors)
                onMoveDisplay(item.display.deviceId, snapped.originX, snapped.originY, saved)
            }
    }

    private func computeLayout(canvasSize: CGSize) -> StageLayout {
        let externalById = Dictionary(uniqueKeysWithValues: externalDisplays.map { ($0.id, $0) })
        let physicalItems: [PhysicalTileItem] = anchors.map { anchor in
            if let ext = externalById[anchor.id] {
                return PhysicalTileItem(
                    id: anchor.id,
                    displayIndex: ext.displayIndex,
                    title: ext.name,
                    badge: ext.specPill,
                    isBuiltIn: false,
                    rect: anchor.rect
                )
            }
            return PhysicalTileItem(
                id: anchor.id,
                displayIndex: 1,
                title: "Built-in Display",
                badge: hostDisplay.specPill,
                isBuiltIn: true,
                rect: anchor.rect
            )
        }
        let fallbackMaxX = anchors.map(\.rect.maxX).max() ?? 1512
        let duetooItems: [DuetooTileItem] = connectedDisplays.enumerated().map { offset, display in
            let rect = deviceBoundsProvider(display.deviceId) ?? DisplayArrangementGeometry.Rect(
                x: fallbackMaxX + Double(offset) * 1200,
                y: 0,
                width: 1228,
                height: 800
            )
            return DuetooTileItem(id: display.deviceId, display: display, rect: rect)
        }
        var allRects = physicalItems.map(\.rect) + duetooItems.map(\.rect)
        if let snap = activeSnap {
            allRects.append(.init(
                x: Double(snap.result.originX),
                y: Double(snap.result.originY),
                width: snap.movingSize.width,
                height: snap.movingSize.height
            ))
        }
        let size = DisplayArrangementGeometry.Size(width: Double(canvasSize.width), height: Double(canvasSize.height))
        let transform = DisplayArrangementGeometry.makeTransform(for: allRects, canvasSize: size, padding: 20)
        return StageLayout(transform: transform, physicalItems: physicalItems, duetooItems: duetooItems)
    }
}

private struct PhysicalTileItem: Identifiable {
    let id: UInt32
    let displayIndex: Int
    let title: String
    let badge: String
    let isBuiltIn: Bool
    let rect: DisplayArrangementGeometry.Rect
}

private struct DuetooTileItem: Identifiable {
    let id: Data
    let display: ControlCenterConnectedDisplay
    let rect: DisplayArrangementGeometry.Rect
}

private struct StageLayout {
    let transform: DisplayArrangementGeometry.CanvasTransform
    let physicalItems: [PhysicalTileItem]
    let duetooItems: [DuetooTileItem]
}
