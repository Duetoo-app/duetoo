import Foundation

/// When the Mac decoder must be recreated (Spec 024 FR-024-43).
public enum CastDecoderPlan {
    public struct State: Equatable, Sendable {
        public var codec: ReverseCastCodec
        public var width: UInt16
        public var height: UInt16
        public var sps: Data
        public var pps: Data
        public var vps: Data?

        public init(
            codec: ReverseCastCodec,
            width: UInt16,
            height: UInt16,
            sps: Data,
            pps: Data,
            vps: Data? = nil
        ) {
            self.codec = codec
            self.width = width
            self.height = height
            self.sps = sps
            self.pps = pps
            self.vps = vps
        }
    }

    public enum Action: Equatable, Sendable {
        case keep
        case recreate
        case flushOnly
    }

    public static func action(
        current: State?,
        incoming: State
    ) -> Action {
        guard let current else { return .recreate }
        if current.codec != incoming.codec
            || current.width != incoming.width
            || current.height != incoming.height
            || current.sps != incoming.sps
            || current.pps != incoming.pps
            || current.vps != incoming.vps {
            return .recreate
        }
        return .keep
    }

    /// Every CAST_CONFIG flushes even when size/codec unchanged.
    public static func onConfig(
        current: State?,
        codec: ReverseCastCodec,
        width: UInt16,
        height: UInt16
    ) -> Action {
        guard let current else { return .recreate }
        if current.codec != codec
            || current.width != width
            || current.height != height {
            return .recreate
        }
        return .flushOnly
    }
}
