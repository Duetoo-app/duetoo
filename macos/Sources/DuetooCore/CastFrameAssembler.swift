import Foundation

/// Assembles CAST_FRAME fragments into access units (Spec 024 §3.3).
public struct CastFrameAssembler: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case needMore
        case frame(AccessUnit)
        case violation(Violation)
    }

    public enum Violation: Equatable, Sendable {
        case gap
        case repeatIndex
        case oversize
        case wrongConfigSeq
        case nonKeyJump
        case badStart
    }

    public struct AccessUnit: Equatable, Sendable {
        public var configSeq: UInt16
        public var frameSeq: UInt32
        public var ptsMs: UInt32
        public var isKey: Bool
        public var data: Data

        public init(
            configSeq: UInt16,
            frameSeq: UInt32,
            ptsMs: UInt32,
            isKey: Bool,
            data: Data
        ) {
            self.configSeq = configSeq
            self.frameSeq = frameSeq
            self.ptsMs = ptsMs
            self.isKey = isKey
            self.data = data
        }
    }

    public private(set) var currentConfigSeq: UInt16?
    private var expectedFrameSeq: UInt32?
    private var assembling: Partial?

    public init() {}

    /// Sets the active config sequence (from CAST_CONFIG). Fragments with a
    /// different seq are violations for that frame only.
    public mutating func noteConfig(seq: UInt16) {
        currentConfigSeq = seq
        assembling = nil
    }

    public mutating func reset() {
        assembling = nil
        expectedFrameSeq = nil
    }

    public mutating func push(
        header: CastFrameHeader,
        data: Data
    ) -> Outcome {
        guard data.count <= CastFrameHeader.maxFragmentData else {
            assembling = nil
            return .violation(.oversize)
        }
        if let config = currentConfigSeq, header.configSeq != config {
            assembling = nil
            return .violation(.wrongConfigSeq)
        }
        if header.fragIndex == 0 {
            return startFrame(header: header, data: data)
        }
        return continueFrame(header: header, data: data)
    }

    private mutating func startFrame(
        header: CastFrameHeader,
        data: Data
    ) -> Outcome {
        if let expected = expectedFrameSeq, header.frameSeq != expected {
            if !header.isKey {
                assembling = nil
                return .violation(.nonKeyJump)
            }
            // KEY after a drop is normal: accept the new seq.
        }
        if header.isLast {
            return finish(
                header: header,
                buffer: data
            )
        }
        assembling = Partial(
            configSeq: header.configSeq,
            frameSeq: header.frameSeq,
            ptsMs: header.ptsMs,
            isKey: header.isKey,
            nextIndex: 1,
            buffer: data
        )
        return .needMore
    }

    private mutating func continueFrame(
        header: CastFrameHeader,
        data: Data
    ) -> Outcome {
        guard var partial = assembling else {
            return .violation(.badStart)
        }
        guard header.configSeq == partial.configSeq,
              header.frameSeq == partial.frameSeq,
              header.ptsMs == partial.ptsMs,
              header.isKey == partial.isKey
        else {
            assembling = nil
            return .violation(.gap)
        }
        if header.fragIndex < partial.nextIndex {
            assembling = nil
            return .violation(.repeatIndex)
        }
        if header.fragIndex > partial.nextIndex {
            assembling = nil
            return .violation(.gap)
        }
        let combined = partial.buffer.count + data.count
        if combined > CastFrameHeader.maxAccessUnit {
            assembling = nil
            return .violation(.oversize)
        }
        partial.buffer.append(data)
        partial.nextIndex += 1
        if header.isLast {
            assembling = nil
            return finish(header: header, buffer: partial.buffer)
        }
        assembling = partial
        return .needMore
    }

    private mutating func finish(
        header: CastFrameHeader,
        buffer: Data
    ) -> Outcome {
        guard buffer.count <= CastFrameHeader.maxAccessUnit else {
            return .violation(.oversize)
        }
        expectedFrameSeq = header.frameSeq &+ 1
        return .frame(AccessUnit(
            configSeq: header.configSeq,
            frameSeq: header.frameSeq,
            ptsMs: header.ptsMs,
            isKey: header.isKey,
            data: buffer
        ))
    }

    private struct Partial: Equatable, Sendable {
        var configSeq: UInt16
        var frameSeq: UInt32
        var ptsMs: UInt32
        var isKey: Bool
        var nextIndex: UInt16
        var buffer: Data
    }
}

/// Splits an access unit into CAST_FRAME fragments (phone side).
public enum CastFrameFragmenter {
    public static let maxFragmentData = CastFrameHeader.maxFragmentData

    public static func fragments(
        configSeq: UInt16,
        frameSeq: UInt32,
        ptsMs: UInt32,
        isKey: Bool,
        accessUnit: Data
    ) -> [ (CastFrameHeader, Data) ]? {
        guard accessUnit.count <= CastFrameHeader.maxAccessUnit else {
            return nil
        }
        if accessUnit.isEmpty {
            let header = CastFrameHeader(
                configSeq: configSeq,
                frameSeq: frameSeq,
                ptsMs: ptsMs,
                frameFlags: flags(isKey: isKey, isLast: true),
                fragIndex: 0
            )
            return [(header, Data())]
        }
        var result: [(CastFrameHeader, Data)] = []
        var offset = 0
        var index: UInt16 = 0
        while offset < accessUnit.count {
            let end = min(offset + maxFragmentData, accessUnit.count)
            let chunk = accessUnit.subdata(in: offset..<end)
            let last = end == accessUnit.count
            let header = CastFrameHeader(
                configSeq: configSeq,
                frameSeq: frameSeq,
                ptsMs: ptsMs,
                frameFlags: flags(isKey: isKey, isLast: last),
                fragIndex: index
            )
            result.append((header, chunk))
            offset = end
            index += 1
        }
        return result
    }

    private static func flags(isKey: Bool, isLast: Bool) -> CastFrameFlags {
        var result: CastFrameFlags = []
        if isKey { result.insert(.key) }
        if isLast { result.insert(.last) }
        return result
    }
}
