import Foundation

/// Classifies active displays by identity for Spec 014 (+ HDMI Spec 013).
///
/// Duetoo virtual panels use vendor `0x544F` ("TO") and product `0x4455`
/// ("DU") — see `VirtualDisplayFactory`. Never select targets by origin.x
/// heuristics or "first non-main".
public enum DisplayIdentityPolicy {
    public static let duetooVendorID: UInt32 = 0x544F
    public static let duetooProductID: UInt32 = 0x4455

    public enum Role: String, Equatable, Sendable {
        case builtin
        case external
        case duetooVirtual
        case unknown
    }

    public struct Snapshot: Equatable, Sendable {
        public var id: UInt32
        public var isMain: Bool
        public var isBuiltin: Bool
        public var vendorID: UInt32
        public var productID: UInt32
        public var serial: UInt32
        public var originX: Int
        public var originY: Int
        public var widthPoints: Int
        public var heightPoints: Int

        public init(
            id: UInt32,
            isMain: Bool,
            isBuiltin: Bool,
            vendorID: UInt32,
            productID: UInt32,
            serial: UInt32,
            originX: Int,
            originY: Int,
            widthPoints: Int,
            heightPoints: Int
        ) {
            self.id = id
            self.isMain = isMain
            self.isBuiltin = isBuiltin
            self.vendorID = vendorID
            self.productID = productID
            self.serial = serial
            self.originX = originX
            self.originY = originY
            self.widthPoints = widthPoints
            self.heightPoints = heightPoints
        }

        public var maxX: Int { originX + widthPoints }

        public var role: Role {
            DisplayIdentityPolicy.role(
                isBuiltin: isBuiltin,
                vendorID: vendorID,
                productID: productID
            )
        }
    }

    public static func role(
        isBuiltin: Bool,
        vendorID: UInt32,
        productID: UInt32
    ) -> Role {
        if vendorID == duetooVendorID && productID == duetooProductID {
            return .duetooVirtual
        }
        if isBuiltin { return .builtin }
        return .external
    }

    public static func isDuetooVirtual(
        vendorID: UInt32,
        productID: UInt32
    ) -> Bool {
        vendorID == duetooVendorID && productID == duetooProductID
    }

    /// Physical (non-Duetoo) displays: built-in + HDMI/external.
    public static func physicalDisplays(
        _ snapshots: [Snapshot]
    ) -> [Snapshot] {
        snapshots.filter { $0.role != .duetooVirtual }
    }

    public static func duetooVirtualDisplays(
        _ snapshots: [Snapshot]
    ) -> [Snapshot] {
        snapshots.filter { $0.role == .duetooVirtual }
    }

    public static func builtinDisplay(
        _ snapshots: [Snapshot]
    ) -> Snapshot? {
        snapshots.first { $0.role == .builtin }
    }

    /// Physical main workspace only — never a Duetoo virtual, even if an
    /// online mirror member reports `isMain` (Bean Round 6 D2).
    public static func mainDisplay(
        _ snapshots: [Snapshot]
    ) -> Snapshot? {
        snapshots.first { $0.isMain && $0.role != .duetooVirtual }
    }

    /// Right edge of the physical desktop (built-in + HDMI). Panels should
    /// be placed at or past this maxX so they do not collide with HDMI.
    public static func physicalDesktopMaxX(
        _ snapshots: [Snapshot]
    ) -> Int {
        let physical = physicalDisplays(snapshots)
        guard !physical.isEmpty else { return 0 }
        return physical.map(\.maxX).max() ?? 0
    }

    /// Mirror should capture the user's primary workspace (`isMain`), which
    /// may be HDMI when an external monitor is the main display.
    public static func mirrorCaptureDisplayID(
        _ snapshots: [Snapshot]
    ) -> UInt32? {
        mainDisplay(snapshots)?.id
    }

    /// Frozen physical-display pin used to re-assert HDMI + built-in after
    /// virtual create/destroy. Match by vendor/product/serial — never index.
    public struct PhysicalPin: Equatable, Sendable {
        public var vendorID: UInt32
        public var productID: UInt32
        public var serial: UInt32
        public var originX: Int
        public var originY: Int
        public var widthPoints: Int
        public var heightPoints: Int
        public var isBuiltin: Bool

        public init(
            vendorID: UInt32,
            productID: UInt32,
            serial: UInt32,
            originX: Int,
            originY: Int,
            widthPoints: Int,
            heightPoints: Int,
            isBuiltin: Bool
        ) {
            self.vendorID = vendorID
            self.productID = productID
            self.serial = serial
            self.originX = originX
            self.originY = originY
            self.widthPoints = widthPoints
            self.heightPoints = heightPoints
            self.isBuiltin = isBuiltin
        }
    }

    public static func physicalPins(from snapshots: [Snapshot]) -> [PhysicalPin] {
        physicalDisplays(snapshots).map { snap in
            PhysicalPin(
                vendorID: snap.vendorID,
                productID: snap.productID,
                serial: snap.serial,
                originX: snap.originX,
                originY: snap.originY,
                widthPoints: snap.widthPoints,
                heightPoints: snap.heightPoints,
                isBuiltin: snap.isBuiltin
            )
        }
    }

    public static func match(
        pin: PhysicalPin,
        in snapshots: [Snapshot]
    ) -> Snapshot? {
        snapshots.first {
            $0.vendorID == pin.vendorID
                && $0.productID == pin.productID
                && $0.serial == pin.serial
        }
    }
}
