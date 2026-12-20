import Foundation

/// Annex-B NAL helpers for reverse cast (Spec 024 §3.7.2 / FR-024-42).
public enum AnnexB {
    public struct ParameterSets: Equatable, Sendable {
        public var vps: Data?
        public var sps: Data
        public var pps: Data

        public init(vps: Data? = nil, sps: Data, pps: Data) {
            self.vps = vps
            self.sps = sps
            self.pps = pps
        }
    }

    public struct Sample: Equatable, Sendable {
        public var parameterSets: ParameterSets?
        public var lengthPrefixedNals: Data

        public init(parameterSets: ParameterSets?, lengthPrefixedNals: Data) {
            self.parameterSets = parameterSets
            self.lengthPrefixedNals = lengthPrefixedNals
        }
    }

    /// Splits Annex-B into raw NAL units (start codes stripped, trailing zeros
    /// on each NAL removed). Accepts mixed 3- and 4-byte start codes.
    public static func splitNals(_ annexB: Data) -> [Data] {
        let bytes = [UInt8](annexB)
        var nals: [Data] = []
        var index = 0
        while index < bytes.count {
            guard let start = findStartCode(bytes, from: index) else { break }
            let nalStart = start.end
            let next = findStartCode(bytes, from: nalStart)?.start
                ?? bytes.count
            if nalStart < next {
                var nal = Array(bytes[nalStart..<next])
                while nal.last == 0 { nal.removeLast() }
                if !nal.isEmpty {
                    nals.append(Data(nal))
                }
            }
            index = next
        }
        return nals
    }

    /// Extracts AVC SPS/PPS or HEVC VPS/SPS/PPS and returns length-prefixed
    /// sample NALs with parameter sets stripped.
    public static func prepareSample(
        _ annexB: Data,
        codec: ReverseCastCodec
    ) -> Sample? {
        let nals = splitNals(annexB)
        guard !nals.isEmpty else { return nil }
        let extracted = extractParameterSets(nals, codec: codec)
        let pref = lengthPrefixed(extracted.samples)
        guard let sps = extracted.sps, let pps = extracted.pps else {
            return Sample(parameterSets: nil, lengthPrefixedNals: pref)
        }
        if codec == .hevc, extracted.vps == nil {
            return nil
        }
        return Sample(
            parameterSets: ParameterSets(vps: extracted.vps, sps: sps, pps: pps),
            lengthPrefixedNals: pref
        )
    }

    private struct ExtractedNals {
        var vps: Data?
        var sps: Data?
        var pps: Data?
        var samples: [Data] = []
    }

    private static func extractParameterSets(
        _ nals: [Data],
        codec: ReverseCastCodec
    ) -> ExtractedNals {
        var out = ExtractedNals()
        for nal in nals {
            guard let type = nalType(nal, codec: codec) else { continue }
            switch (codec, type) {
            case (.avc, 7), (.hevc, 33): out.sps = nal
            case (.avc, 8), (.hevc, 34): out.pps = nal
            case (.hevc, 32): out.vps = nal
            default: out.samples.append(nal)
            }
        }
        return out
    }

    public static func lengthPrefixed(_ nals: [Data]) -> Data {
        var out = Data()
        for nal in nals {
            out.appendBigEndian(UInt32(nal.count))
            out.append(nal)
        }
        return out
    }

    public static func nalType(_ nal: Data, codec: ReverseCastCodec) -> Int? {
        guard !nal.isEmpty else { return nil }
        switch codec {
        case .avc:
            return Int(nal[0] & 0x1F)
        case .hevc:
            return Int((nal[0] >> 1) & 0x3F)
        }
    }

    private static func findStartCode(
        _ bytes: [UInt8],
        from: Int
    ) -> (start: Int, end: Int)? {
        var index = from
        while index + 2 < bytes.count {
            if bytes[index] == 0, bytes[index + 1] == 0 {
                if bytes[index + 2] == 1 {
                    return (index, index + 3)
                }
                if index + 3 < bytes.count, bytes[index + 2] == 0, bytes[index + 3] == 1 {
                    return (index, index + 4)
                }
            }
            index += 1
        }
        return nil
    }
}
