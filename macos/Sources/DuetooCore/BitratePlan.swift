import Foundation

/// Pure bitrate policy (Spec 016 Decision 1). No VideoToolbox dependency.
public enum BitratePlan {
    /// Target average bitrate for a plan size / fps / preset / link.
    public static func targetBps(
        pixelWidth: Int,
        pixelHeight: Int,
        fps: Int,
        preset: QualityPreset,
        link: LinkKind,
        codec: StreamCodec = .avc
    ) -> Int {
        let pixels = max(1, pixelWidth) * max(1, pixelHeight)
        let rate = max(1, fps)
        var bpp = preset.bpp
        if codec == .hevc {
            // Phase C: ~70% of H.264 bpp for equal quality (Decision 4 / SC).
            bpp *= 0.70
        }
        let raw = Double(pixels) * Double(rate) * bpp * link.targetMultiplier
        let clamped = min(
            Double(link.absoluteCeilBps),
            max(Double(link.absoluteFloorBps), raw)
        )
        return Int(clamped.rounded())
    }

    /// VideoToolbox DataRateLimits: bytes-per-second over a 1 s window.
    public static func dataRateLimitBytesPerSecond(averageBps: Int) -> Int {
        max(1, averageBps / 8)
    }
}

/// Negotiated stream codec (Spec 016 Phase C).
public enum StreamCodec: Equatable, Sendable {
    case avc
    case hevc

    /// HELLO / HACK profile_idc sentinel for HEVC Main (additive on v3).
    public static let hevcProfileIdc: UInt8 = 0x80
}

/// Capability negotiation helpers (Spec 016 Decision 4).
public enum CodecNegotiation {
    /// True when HELLO advertises the HEVC sentinel profile entry.
    public static func helloSupportsHevc(_ hello: HelloMessage) -> Bool {
        hello.profiles.contains { $0.profile == StreamCodec.hevcProfileIdc }
    }

    /// AVC profiles only (strips HEVC sentinel before Handshake.choose).
    public static func avcProfiles(from hello: HelloMessage) -> [AvcProfile] {
        hello.profiles.filter { $0.profile != StreamCodec.hevcProfileIdc }
    }

    /// Prefer HEVC when both sides support it; else AVC.
    public static func choose(
        hello: HelloMessage,
        hostSupportsHevc: Bool
    ) -> StreamCodec {
        if hostSupportsHevc, helloSupportsHevc(hello) {
            return .hevc
        }
        return .avc
    }

    /// Map HACK/ACK profile_idc to StreamCodec.
    public static func streamCodec(ackProfile: UInt8) -> StreamCodec {
        ackProfile == StreamCodec.hevcProfileIdc ? .hevc : .avc
    }
}

/// Resolve encode codec for a display source from per-device negotiations.
public enum SessionCodecPolicy {
    /// Per-session sources use that device's codec. Shared sources (legacy
    /// primary Mirror) fall back to AVC when any consumer is AVC-only.
    public static func codec(
        for sourceId: DisplaySourceID,
        bindings: [SessionDisplayBinding],
        codecsByDevice: [Data: StreamCodec],
        fallback: StreamCodec = .avc
    ) -> StreamCodec {
        let codecs = bindings
            .filter { $0.sourceId == sourceId }
            .compactMap { codecsByDevice[$0.deviceId] }
        guard !codecs.isEmpty else { return fallback }
        if codecs.contains(.avc) { return .avc }
        if codecs.contains(.hevc) { return .hevc }
        return fallback
    }
}
