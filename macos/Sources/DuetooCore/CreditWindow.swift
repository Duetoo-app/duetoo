import Foundation

/// A flow-control window in body bytes (Spec 029 section 2.6).
///
/// The receiver of a direction owns the window; the sender spends it with
/// `consume` and the receiver (or a `CREDIT` message) refills it with `grow`.
public struct CreditWindow: Equatable, Sendable {
    /// No window may exceed 2^31 - 1 bytes.
    public static let maxWindow: UInt32 = 0x7FFF_FFFF

    public private(set) var available: UInt32

    public init(_ initial: UInt32) {
        available = min(initial, Self.maxWindow)
    }

    /// How many more bytes the window can take before it hits the ceiling.
    public var headroom: UInt32 { Self.maxWindow - available }

    /// Spends credit; refuses (and changes nothing) when it would overdraw.
    public mutating func consume(_ bytes: UInt32) -> Bool {
        guard bytes <= available else { return false }
        available -= bytes
        return true
    }

    /// Adds credit; refuses (and changes nothing) when it would overflow.
    public mutating func grow(_ bytes: UInt32) -> Bool {
        guard bytes <= headroom else { return false }
        available += bytes
        return true
    }
}
