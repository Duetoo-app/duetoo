import Foundation

/// Pure-Swift geometry, coordinate scaling, magnetic edge snapping, and saved
/// placement math for interactive display arrangement (built-in anchored at 0,0).
public enum DisplayArrangementGeometry {
    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct Size: Equatable, Sendable {
        public var width: Double
        public var height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    public struct Rect: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var minX: Double { x }
        public var maxX: Double { x + width }
        public var minY: Double { y }
        public var maxY: Double { y + height }
        public var midX: Double { x + width / 2 }
        public var midY: Double { y + height / 2 }

        public func overlaps(_ other: Rect, epsilon: Double = 0.5) -> Bool {
            minX + epsilon < other.maxX
                && maxX - epsilon > other.minX
                && minY + epsilon < other.maxY
                && maxY - epsilon > other.minY
        }
    }

    public enum SnapEdge: String, Codable, Equatable, Sendable, CaseIterable {
        case left
        case right
        case top
        case bottom
    }

    public struct Anchor: Equatable, Sendable {
        public var id: UInt32
        public var rect: Rect

        public init(id: UInt32, rect: Rect) {
            self.id = id
            self.rect = rect
        }
    }

    public struct SnapResult: Equatable, Sendable {
        public var originX: Int32
        public var originY: Int32
        public var edge: SnapEdge
        public var anchorId: UInt32

        public var rect: Rect { Rect(x: Double(originX), y: Double(originY), width: 0, height: 0) }

        public init(originX: Int32, originY: Int32, edge: SnapEdge, anchorId: UInt32) {
            self.originX = originX
            self.originY = originY
            self.edge = edge
            self.anchorId = anchorId
        }
    }

    public struct SavedPlacement: Codable, Equatable, Sendable {
        public var edge: SnapEdge
        public var anchorDisplayId: UInt32
        /// Offset along the shared edge (Y offset for left/right, X offset for top/bottom).
        public var offsetAlongEdge: Double

        public init(edge: SnapEdge, anchorDisplayId: UInt32, offsetAlongEdge: Double) {
            self.edge = edge
            self.anchorDisplayId = anchorDisplayId
            self.offsetAlongEdge = offsetAlongEdge
        }
    }

    public struct CanvasTransform: Equatable, Sendable {
        public var scale: Double
        public var offsetX: Double
        public var offsetY: Double

        public init(scale: Double, offsetX: Double, offsetY: Double) {
            self.scale = scale
            self.offsetX = offsetX
            self.offsetY = offsetY
        }

        public func toCanvas(_ rect: Rect) -> Rect {
            Rect(
                x: rect.x * scale + offsetX,
                y: rect.y * scale + offsetY,
                width: max(rect.width * scale, 1),
                height: max(rect.height * scale, 1)
            )
        }

        public func toRealOrigin(canvasX: Double, canvasY: Double) -> Point {
            let safeScale = max(scale, 0.0001)
            return Point(
                x: (canvasX - offsetX) / safeScale,
                y: (canvasY - offsetY) / safeScale
            )
        }
    }

    /// Computes a uniform scale + centering transform fitting `rects` inside `canvasSize`.
    public static func makeTransform(
        for rects: [Rect],
        canvasSize: Size,
        padding: Double = 24
    ) -> CanvasTransform {
        guard !rects.isEmpty else {
            return CanvasTransform(scale: 1, offsetX: canvasSize.width / 2, offsetY: canvasSize.height / 2)
        }
        let minX = rects.map(\.minX).min() ?? 0
        let maxX = rects.map(\.maxX).max() ?? 1
        let minY = rects.map(\.minY).min() ?? 0
        let maxY = rects.map(\.maxY).max() ?? 1
        let spanW = max(maxX - minX, 1)
        let spanH = max(maxY - minY, 1)
        let availW = max(canvasSize.width - padding * 2, 1)
        let availH = max(canvasSize.height - padding * 2, 1)
        let scale = min(availW / spanW, availH / spanH)
        let contentW = spanW * scale
        let contentH = spanH * scale
        let offsetX = (canvasSize.width - contentW) / 2 - minX * scale
        let offsetY = (canvasSize.height - contentH) / 2 - minY * scale
        return CanvasTransform(scale: scale, offsetX: offsetX, offsetY: offsetY)
    }

    /// Magnetically snaps `movingSize` dropped at `targetOrigin` to the nearest valid
    /// edge (left, right, top, bottom) of `anchors` with zero overlap and zero dead gap.
    public static func snap(
        movingSize: Size,
        targetOrigin: Point,
        anchors: [Anchor]
    ) -> SnapResult? {
        guard !anchors.isEmpty else { return nil }
        let moving = Rect(
            x: targetOrigin.x,
            y: targetOrigin.y,
            width: max(movingSize.width, 1),
            height: max(movingSize.height, 1)
        )
        let otherRects = anchors.map(\.rect)
        var best: (result: SnapResult, distSq: Double)?

        for anchor in anchors {
            for edge in SnapEdge.allCases {
                let candidate = candidateOrigin(
                    movingSize: Size(width: moving.width, height: moving.height),
                    targetOrigin: targetOrigin,
                    anchor: anchor.rect,
                    edge: edge
                )
                let candidateRect = Rect(
                    x: Double(candidate.x),
                    y: Double(candidate.y),
                    width: moving.width,
                    height: moving.height
                )
                if otherRects.contains(where: { candidateRect.overlaps($0) }) {
                    continue
                }
                let dx = candidateRect.midX - moving.midX
                let dy = candidateRect.midY - moving.midY
                let distSq = dx * dx + dy * dy
                if best == nil || distSq < best!.distSq {
                    best = (
                        SnapResult(
                            originX: candidate.x,
                            originY: candidate.y,
                            edge: edge,
                            anchorId: anchor.id
                        ),
                        distSq
                    )
                }
            }
        }

        if let best { return best.result }
        // Fallback: park cleanly to the right of the rightmost anchor at y = 0.
        let rightmost = anchors.max(by: { $0.rect.maxX < $1.rect.maxX })!
        return SnapResult(
            originX: Int32(rightmost.rect.maxX.rounded()),
            originY: 0,
            edge: .right,
            anchorId: rightmost.id
        )
    }

    /// Computes a `SavedPlacement` describing how a snapped origin sits relative to its anchor.
    public static func makeSavedPlacement(
        snapped: SnapResult,
        anchors: [Anchor]
    ) -> SavedPlacement? {
        guard let anchor = anchors.first(where: { $0.id == snapped.anchorId }) else {
            return nil
        }
        let offset: Double
        switch snapped.edge {
        case .left, .right:
            offset = Double(snapped.originY) - anchor.rect.minY
        case .top, .bottom:
            offset = Double(snapped.originX) - anchor.rect.minX
        }
        return SavedPlacement(
            edge: snapped.edge,
            anchorDisplayId: snapped.anchorId,
            offsetAlongEdge: offset
        )
    }

    /// Restores a real CoreGraphics origin from a saved placement against current `anchors`.
    public static func preferredOrigin(
        for placement: SavedPlacement,
        movingSize: Size,
        anchors: [Anchor]
    ) -> (x: Int32, y: Int32)? {
        guard let anchor = anchors.first(where: { $0.id == placement.anchorDisplayId })
                ?? anchors.first
        else { return nil }
        let target: Point
        switch placement.edge {
        case .left:
            target = Point(
                x: anchor.rect.minX - movingSize.width,
                y: anchor.rect.minY + placement.offsetAlongEdge
            )
        case .right:
            target = Point(
                x: anchor.rect.maxX,
                y: anchor.rect.minY + placement.offsetAlongEdge
            )
        case .top:
            target = Point(
                x: anchor.rect.minX + placement.offsetAlongEdge,
                y: anchor.rect.minY - movingSize.height
            )
        case .bottom:
            target = Point(
                x: anchor.rect.minX + placement.offsetAlongEdge,
                y: anchor.rect.maxY
            )
        }
        let snapped = snap(movingSize: movingSize, targetOrigin: target, anchors: anchors)
        return snapped.map { ($0.originX, $0.originY) }
    }

    private static func candidateOrigin(
        movingSize: Size,
        targetOrigin: Point,
        anchor: Rect,
        edge: SnapEdge
    ) -> (x: Int32, y: Int32) {
        switch edge {
        case .right:
            let clampedY = clamp(
                targetOrigin.y,
                min: anchor.minY - movingSize.height + 100,
                max: anchor.maxY - 100
            )
            return (Int32(anchor.maxX.rounded()), Int32(clampedY.rounded()))
        case .left:
            let clampedY = clamp(
                targetOrigin.y,
                min: anchor.minY - movingSize.height + 100,
                max: anchor.maxY - 100
            )
            return (Int32((anchor.minX - movingSize.width).rounded()), Int32(clampedY.rounded()))
        case .top:
            let clampedX = clamp(
                targetOrigin.x,
                min: anchor.minX - movingSize.width + 100,
                max: anchor.maxX - 100
            )
            return (Int32(clampedX.rounded()), Int32((anchor.minY - movingSize.height).rounded()))
        case .bottom:
            let clampedX = clamp(
                targetOrigin.x,
                min: anchor.minX - movingSize.width + 100,
                max: anchor.maxX - 100
            )
            return (Int32(clampedX.rounded()), Int32(anchor.maxY.rounded()))
        }
    }

    private static func clamp(_ value: Double, min lo: Double, max hi: Double) -> Double {
        if lo > hi { return lo }
        return min(max(value, lo), hi)
    }
}
