import AVFoundation
import CoreMedia
import DuetooCore
import VideoToolbox

/// Feeds Annex-B access units into AVSampleBufferDisplayLayer (Decision 4).
@MainActor
final class CastVideoDecoder {
    private weak var layer: AVSampleBufferDisplayLayer?
    private var formatDesc: CMFormatDescription?
    private var decoderState: CastDecoderPlan.State?
    private var framesEnqueued = 0
    private(set) var backlogFrames = 0

    init(layer: AVSampleBufferDisplayLayer) {
        self.layer = layer
    }

    func configure(from sample: AnnexB.Sample, config: CastConfig) {
        guard let sets = sample.parameterSets else { return }
        let next = CastDecoderPlan.State(
            codec: config.codec,
            width: config.width,
            height: config.height,
            sps: sets.sps,
            pps: sets.pps,
            vps: sets.vps
        )
        let action = CastDecoderPlan.action(current: decoderState, incoming: next)
        if action == .recreate || formatDesc == nil {
            formatDesc = makeFormatDescription(sets: sets, codec: config.codec)
            decoderState = next
            layer?.flush()
        } else if action == .flushOnly {
            layer?.flush()
        }
    }

    func flush() {
        layer?.flush()
        backlogFrames = 0
    }

    func feed(accessUnit: Data, codec: ReverseCastCodec, ptsMs: UInt32) {
        guard let sample = AnnexB.prepareSample(accessUnit, codec: codec),
              let formatDesc,
              let layer
        else { return }
        if sample.parameterSets != nil, let state = decoderState {
            // Refresh format if parameter sets changed mid-stream.
            let refreshed = CastDecoderPlan.State(
                codec: state.codec,
                width: state.width,
                height: state.height,
                sps: sample.parameterSets?.sps ?? state.sps,
                pps: sample.parameterSets?.pps ?? state.pps,
                vps: sample.parameterSets?.vps ?? state.vps
            )
            if CastDecoderPlan.action(current: decoderState, incoming: refreshed)
                == .recreate {
                self.formatDesc = makeFormatDescription(
                    sets: sample.parameterSets!,
                    codec: codec
                )
                decoderState = refreshed
                layer.flush()
            }
        }
        guard !sample.lengthPrefixedNals.isEmpty,
              let block = makeBlockBuffer(sample.lengthPrefixedNals),
              let buffer = makeSampleBuffer(
                block: block,
                format: formatDesc,
                ptsMs: ptsMs
              )
        else { return }
        if layer.status == .failed {
            DuetooLog.log("CastVideoDecoder layer failed: \(String(describing: layer.error)) — flushing")
            layer.flush()
        }
        if #available(macOS 11.0, *) {
            layer.enqueue(buffer)
        }
        framesEnqueued += 1
        if framesEnqueued == 1 || framesEnqueued % 120 == 0 {
            DuetooLog.log(
                "CastVideoDecoder enqueued frame #\(framesEnqueued) " +
                "bytes=\(sample.lengthPrefixedNals.count) status=\(layer.status.rawValue)"
            )
        }
        backlogFrames = min(backlogFrames + 1, 8)
    }

    private func makeFormatDescription(
        sets: AnnexB.ParameterSets,
        codec: ReverseCastCodec
    ) -> CMFormatDescription? {
        switch codec {
        case .avc:
            return makeAvcFormatDescription(sets: sets)
        case .hevc:
            return makeHevcFormatDescription(sets: sets)
        }
    }

    private func makeAvcFormatDescription(
        sets: AnnexB.ParameterSets
    ) -> CMFormatDescription? {
        var format: CMFormatDescription?
        let status = sets.sps.withUnsafeBytes { spsPtr in
            sets.pps.withUnsafeBytes { ppsPtr in
                let sps = spsPtr.bindMemory(to: UInt8.self).baseAddress!
                let pps = ppsPtr.bindMemory(to: UInt8.self).baseAddress!
                let sizes = [sets.sps.count, sets.pps.count]
                return sizes.withUnsafeBufferPointer { sizeBuf in
                    var pointers = [sps, pps]
                    return pointers.withUnsafeMutableBufferPointer { ptrBuf in
                        CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 2,
                            parameterSetPointers: ptrBuf.baseAddress!,
                            parameterSetSizes: sizeBuf.baseAddress!,
                            nalUnitHeaderLength: 4,
                            formatDescriptionOut: &format
                        )
                    }
                }
            }
        }
        return status == noErr ? format : nil
    }

    private func makeHevcFormatDescription(
        sets: AnnexB.ParameterSets
    ) -> CMFormatDescription? {
        guard let vps = sets.vps else { return nil }
        var format: CMFormatDescription?
        let status = vps.withUnsafeBytes { vpsPtr in
            sets.sps.withUnsafeBytes { spsPtr in
                sets.pps.withUnsafeBytes { ppsPtr in
                    let vpsBase = vpsPtr.bindMemory(to: UInt8.self).baseAddress!
                    let spsBase = spsPtr.bindMemory(to: UInt8.self).baseAddress!
                    let ppsBase = ppsPtr.bindMemory(to: UInt8.self).baseAddress!
                    let sizes = [vps.count, sets.sps.count, sets.pps.count]
                    return sizes.withUnsafeBufferPointer { sizeBuf in
                        var pointers = [vpsBase, spsBase, ppsBase]
                        return pointers.withUnsafeMutableBufferPointer { ptrBuf in
                            CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                                allocator: kCFAllocatorDefault,
                                parameterSetCount: 3,
                                parameterSetPointers: ptrBuf.baseAddress!,
                                parameterSetSizes: sizeBuf.baseAddress!,
                                nalUnitHeaderLength: 4,
                                extensions: nil,
                                formatDescriptionOut: &format
                            )
                        }
                    }
                }
            }
        }
        return status == noErr ? format : nil
    }

    private func makeBlockBuffer(_ data: Data) -> CMBlockBuffer? {
        var block: CMBlockBuffer?
        let status = data.withUnsafeBytes { _ in
            CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault,
                memoryBlock: nil,
                blockLength: data.count,
                blockAllocator: kCFAllocatorDefault,
                customBlockSource: nil,
                offsetToData: 0,
                dataLength: data.count,
                flags: 0,
                blockBufferOut: &block
            )
        }
        guard status == noErr, let block else { return nil }
        _ = data.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(
                with: raw.baseAddress!,
                blockBuffer: block,
                offsetIntoDestination: 0,
                dataLength: data.count
            )
        }
        return block
    }

    private func makeSampleBuffer(
        block: CMBlockBuffer,
        format: CMFormatDescription,
        ptsMs: UInt32
    ) -> CMSampleBuffer? {
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: CMTimeValue(ptsMs), timescale: 1000),
            decodeTimeStamp: .invalid
        )
        var sampleSize = CMBlockBufferGetDataLength(block)
        let status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: block,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sample
        )
        guard status == noErr, let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(
            sample, createIfNecessary: true
        ) as? [NSMutableDictionary],
           let first = attachments.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        return sample
    }
}
