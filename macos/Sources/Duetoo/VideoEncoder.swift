import Foundation
import VideoToolbox
import CoreMedia
import CoreVideo
import DuetooCore

extension ChosenProfile {
    var videoToolboxLevel: CFString {
        switch self {
        case .high:
            return kVTProfileLevel_H264_High_AutoLevel
        case .main:
            return kVTProfileLevel_H264_Main_AutoLevel
        case .baseline:
            return kVTProfileLevel_H264_Baseline_AutoLevel
        }
    }
}

class VideoEncoder {
    private var compressionSession: VTCompressionSession?
    fileprivate let completionSlot = EncodeCompletionSlot()
    private var skippedOutputs = 0
    var profileLevel: CFString = kVTProfileLevel_H264_High_AutoLevel
    var expectedFrameRate: Int = 60
    /// Spec 016 — bits/sec from BitratePlan (replaces fixed 10 Mbps).
    var averageBitRate: Int = 10_000_000
    /// Spec 016 Phase C — AVC or HEVC session.
    var streamCodec: StreamCodec = .avc

    private let forceKeyFrameLock = NSLock()
    private var forceNextKeyFrame = false

    /// Single encode-owner queue (Spec 013). Shared with capture when injected.
    let encoderQueue: DispatchQueue

    init(ownerQueue: DispatchQueue? = nil) {
        self.encoderQueue = ownerQueue ?? DispatchQueue(
            label: "com.duetoo.encoder",
            qos: .userInitiated
        )
        setupEncoder()
    }

    /// Live ABR retune (Spec 016 Phase B). Safe to call off the owner queue.
    func updateAverageBitRate(_ bps: Int) {
        encoderQueue.async { [weak self] in
            guard let self else { return }
            self.averageBitRate = bps
            guard let session = self.compressionSession else { return }
            VTSessionSetProperty(
                session,
                key: kVTCompressionPropertyKey_AverageBitRate,
                value: bps as CFNumber
            )
            let bytesPerSec = BitratePlan.dataRateLimitBytesPerSecond(
                averageBps: bps
            )
            let limits: [Any] = [bytesPerSec as CFNumber, 1 as CFNumber]
            VTSessionSetProperty(
                session,
                key: kVTCompressionPropertyKey_DataRateLimits,
                value: limits as CFArray
            )
        }
    }

    /// Ask the next encode for an IDR (mid-stream joiner / second device).
    func requestKeyFrame() {
        forceKeyFrameLock.lock()
        forceNextKeyFrame = true
        forceKeyFrameLock.unlock()
    }

    deinit {
        if let session = compressionSession {
            VTCompressionSessionInvalidate(session)
        }
    }

    private func setupEncoder() {
        // We'll set up the encoder when we get the first frame
        // This allows us to match the input format exactly
    }

    func encode(sampleBuffer: CMSampleBuffer, completion: @escaping (Data) -> Void) {
        // Always hop onto the owner queue so encode never runs on main
        // even if a caller forgets (Decision 2).
        encoderQueue.async { [weak self] in
            self?.encodeOnQueue(sampleBuffer: sampleBuffer, completion: completion)
        }
    }

    private func encodeOnQueue(
        sampleBuffer: CMSampleBuffer,
        completion: @escaping (Data) -> Void
    ) {
        // Every submitted frame finishes exactly once (Spec 019 BUG-2); the
        // token rides along as the VT source refcon so late callbacks of an
        // abandoned frame cannot complete a newer one.
        let token = completionSlot.arm(completion)
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            completionSlot.complete(token: token, with: Data())
            return
        }

        if compressionSession == nil {
            let width = CVPixelBufferGetWidth(imageBuffer)
            let height = CVPixelBufferGetHeight(imageBuffer)
            createCompressionSession(width: width, height: height)
        }

        guard let session = compressionSession else {
            completionSlot.complete(token: token, with: Data())
            return
        }

        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        forceKeyFrameLock.lock()
        let forceKey = forceNextKeyFrame
        if forceKey { forceNextKeyFrame = false }
        forceKeyFrameLock.unlock()
        let frameProperties: CFDictionary? = forceKey
            ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true as CFBoolean] as CFDictionary
            : nil

        let status = VTCompressionSessionEncodeFrame(
            session,
            imageBuffer: imageBuffer,
            presentationTimeStamp: presentationTime,
            duration: .invalid,
            frameProperties: frameProperties,
            sourceFrameRefcon: UnsafeMutableRawPointer(bitPattern: UInt(token)),
            infoFlagsOut: nil
        )
        if status != noErr {
            completionSlot.complete(token: token, with: Data())
        }
    }

    /// Runs on `encoderQueue`: finish the frame and log why it carried no data.
    fileprivate func finishFrame(token: UInt64, payload: Data, skipReason: String?) {
        if let skipReason {
            skippedOutputs += 1
            if skippedOutputs <= 5 || skippedOutputs % 120 == 0 {
                DuetooLog.log("Encode output skipped (\(skippedOutputs)): \(skipReason)")
            }
        }
        completionSlot.complete(token: token, with: payload)
    }

    private func createCompressionSession(width: Int, height: Int) {
        let encoderSpecification: CFDictionary = [
            kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true
        ] as CFDictionary

        let codecType: CMVideoCodecType = streamCodec == .hevc
            ? kCMVideoCodecType_HEVC
            : kCMVideoCodecType_H264

        var session: VTCompressionSession?

        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: codecType,
            encoderSpecification: encoderSpecification,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: encodeOutputCallback,
            refcon: Unmanaged.passUnretained(self).toOpaque(),
            compressionSessionOut: &session
        )

        guard status == noErr, let session = session else {
            print("Failed to create compression session: \(status)")
            return
        }

        let bytesPerSec = BitratePlan.dataRateLimitBytesPerSecond(
            averageBps: averageBitRate
        )
        let dataRateLimits: [Any] = [bytesPerSec as CFNumber, 1 as CFNumber]

        // Spec 016 Decision 1 — AverageBitRate + DataRateLimits; RealTime; no B-frames.
        let properties: [(CFString, Any)] = [
            (kVTCompressionPropertyKey_RealTime, true),
            (kVTCompressionPropertyKey_ProfileLevel, hevcOrAvcProfileLevel()),
            (kVTCompressionPropertyKey_MaxKeyFrameInterval, expectedFrameRate),
            (kVTCompressionPropertyKey_AverageBitRate, averageBitRate),
            (kVTCompressionPropertyKey_DataRateLimits, dataRateLimits),
            (kVTCompressionPropertyKey_ExpectedFrameRate, expectedFrameRate),
            (kVTCompressionPropertyKey_AllowFrameReordering, false),
        ]

        for (key, value) in properties {
            VTSessionSetProperty(session, key: key, value: value as CFTypeRef)
        }

        VTCompressionSessionPrepareToEncodeFrames(session)

        self.compressionSession = session
        print(
            "Compression session created: \(width)x\(height) " +
            "codec=\(streamCodec) bps=\(averageBitRate)"
        )
    }

    private func hevcOrAvcProfileLevel() -> CFString {
        if streamCodec == .hevc {
            return kVTProfileLevel_HEVC_Main_AutoLevel
        }
        return profileLevel
    }
}

// MARK: - Parameter sets (Annex-B)

private func appendParameterSets(
    to data: inout Data,
    formatDescription: CMFormatDescription,
    codec: StreamCodec
) {
    if codec == .hevc {
        appendHevcParameterSets(to: &data, formatDescription: formatDescription)
    } else {
        appendAvcParameterSets(to: &data, formatDescription: formatDescription)
    }
}

private func appendHevcParameterSets(
    to data: inout Data,
    formatDescription: CMFormatDescription
) {
    let start: [UInt8] = [0, 0, 0, 1]
    var count = 0
    var headerLength: Int32 = 0
    CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
        formatDescription,
        parameterSetIndex: 0,
        parameterSetPointerOut: nil,
        parameterSetSizeOut: nil,
        parameterSetCountOut: &count,
        nalUnitHeaderLengthOut: &headerLength
    )
    for index in 0..<count {
        var pointer: UnsafePointer<UInt8>?
        var size = 0
        let status = CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
            formatDescription,
            parameterSetIndex: index,
            parameterSetPointerOut: &pointer,
            parameterSetSizeOut: &size,
            parameterSetCountOut: nil,
            nalUnitHeaderLengthOut: nil
        )
        guard status == noErr, let pointer else { continue }
        data.append(contentsOf: start)
        data.append(pointer, count: size)
    }
}

private func appendAvcParameterSets(
    to data: inout Data,
    formatDescription: CMFormatDescription
) {
    let start: [UInt8] = [0, 0, 0, 1]
    var spsPointer: UnsafePointer<UInt8>?
    var spsSize = 0
    var ppsPointer: UnsafePointer<UInt8>?
    var ppsSize = 0
    var spsCount = 0
    var headerLength: Int32 = 0
    CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
        formatDescription,
        parameterSetIndex: 0,
        parameterSetPointerOut: &spsPointer,
        parameterSetSizeOut: &spsSize,
        parameterSetCountOut: &spsCount,
        nalUnitHeaderLengthOut: &headerLength
    )
    CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
        formatDescription,
        parameterSetIndex: 1,
        parameterSetPointerOut: &ppsPointer,
        parameterSetSizeOut: &ppsSize,
        parameterSetCountOut: nil,
        nalUnitHeaderLengthOut: nil
    )
    if let sps = spsPointer, let pps = ppsPointer {
        data.append(contentsOf: start)
        data.append(sps, count: spsSize)
        data.append(contentsOf: start)
        data.append(pps, count: ppsSize)
    }
}

// MARK: - Compression Callback
private let encodeOutputCallback: VTCompressionOutputCallback = {
    refcon, sourceFrameRefcon, status, infoFlags, sampleBuffer in
    guard let refcon else { return }
    let encoder = Unmanaged<VideoEncoder>.fromOpaque(refcon).takeUnretainedValue()
    let token = UInt64(UInt(bitPattern: sourceFrameRefcon))
    var extracted = Data()
    if status == noErr, let sampleBuffer {
        extracted = extractAnnexB(sampleBuffer, codec: encoder.streamCodec)
    }
    let hasSampleBuffer = sampleBuffer != nil
    let payload = EncodeOutputPolicy.payload(
        status: status,
        hasSampleBuffer: hasSampleBuffer,
        extracted: extracted
    )
    let skipReason = EncodeOutputPolicy.skipReason(
        status: status,
        hasSampleBuffer: hasSampleBuffer,
        extracted: extracted
    )
    // Hop back to the encode owner queue before touching encoder state.
    encoder.encoderQueue.async {
        encoder.finishFrame(token: token, payload: payload, skipReason: skipReason)
    }
}

private func extractAnnexB(_ sampleBuffer: CMSampleBuffer, codec: StreamCodec) -> Data {
    var isKeyframe = true
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(
        sampleBuffer,
        createIfNecessary: false
    ) as? [[CFString: Any]],
       let first = attachments.first {
        isKeyframe = !(first[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)
    }

    var data = Data()
    if isKeyframe,
       let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) {
        appendParameterSets(
            to: &data,
            formatDescription: formatDescription,
            codec: codec
        )
    }
    if let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
        appendNalUnits(from: dataBuffer, to: &data)
    }
    return data
}

private func appendNalUnits(from dataBuffer: CMBlockBuffer, to data: inout Data) {
    var length = 0
    var dataPointer: UnsafeMutablePointer<Int8>?
    CMBlockBufferGetDataPointer(
        dataBuffer,
        atOffset: 0,
        lengthAtOffsetOut: nil,
        totalLengthOut: &length,
        dataPointerOut: &dataPointer
    )
    guard let pointer = dataPointer else { return }
    var offset = 0
    while offset < length {
        var nalLength: UInt32 = 0
        memcpy(&nalLength, pointer + offset, 4)
        nalLength = CFSwapInt32BigToHost(nalLength)
        data.append(contentsOf: [0, 0, 0, 1])
        offset += 4
        data.append(
            UnsafeBufferPointer(
                start: UnsafePointer(pointer + offset),
                count: Int(nalLength)
            )
        )
        offset += Int(nalLength)
    }
}
