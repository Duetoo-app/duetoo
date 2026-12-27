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
    fileprivate var callback: ((Data) -> Void)?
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
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            // Must invoke completion so callers can clear in-flight slots.
            completion(Data())
            return
        }

        // Create session on first frame
        if compressionSession == nil {
            let width = CVPixelBufferGetWidth(imageBuffer)
            let height = CVPixelBufferGetHeight(imageBuffer)
            createCompressionSession(width: width, height: height)
        }

        self.callback = completion

        guard let session = compressionSession else {
            // Create failed — still clear caller backpressure.
            completion(Data())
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
            sourceFrameRefcon: nil,
            infoFlagsOut: nil
        )
        if status != noErr {
            completion(Data())
        }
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

        applyCompressionProperties(to: session)
        VTCompressionSessionPrepareToEncodeFrames(session)

        self.compressionSession = session
        print(
            "Compression session created: \(width)x\(height) " +
            "codec=\(streamCodec) bps=\(averageBitRate)"
        )
    }

    private func applyCompressionProperties(to session: VTCompressionSession) {
        let bytesPerSec = BitratePlan.dataRateLimitBytesPerSecond(
            averageBps: averageBitRate
        )
        let dataRateLimits: [Any] = [bytesPerSec as CFNumber, 1 as CFNumber]
        // Spec 016 Decision 1 — AverageBitRate + DataRateLimits; RealTime; no B-frames.
        // 5s IDR interval avoids 50 KB Wi-Fi spikes every second (on-demand IDR handles recovery).
        var properties: [(CFString, Any)] = [
            (kVTCompressionPropertyKey_RealTime, true),
            (kVTCompressionPropertyKey_ProfileLevel, hevcOrAvcProfileLevel()),
            (kVTCompressionPropertyKey_MaxKeyFrameInterval, expectedFrameRate * 5),
            (kVTCompressionPropertyKey_MaxFrameDelayCount, 1),
            (kVTCompressionPropertyKey_AverageBitRate, averageBitRate),
            (kVTCompressionPropertyKey_DataRateLimits, dataRateLimits),
            (kVTCompressionPropertyKey_ExpectedFrameRate, expectedFrameRate),
            (kVTCompressionPropertyKey_AllowFrameReordering, false)
        ]
        if #available(macOS 14.0, *) {
            properties.append(
                (kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, true)
            )
        }
        for (key, value) in properties {
            VTSessionSetProperty(session, key: key, value: value as CFTypeRef)
        }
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
    
    guard status == noErr else {
        print("Encoding error: \(status)")
        return
    }
    
    guard let sampleBuffer = sampleBuffer else { return }
    
    let encoder = Unmanaged<VideoEncoder>.fromOpaque(refcon!).takeUnretainedValue()
    
    // Check if this is a keyframe
    var isKeyframe = true
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]],
       let first = attachments.first {
        isKeyframe = !(first[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)
    }
    
    // Extract parameter sets for keyframes (AVC SPS/PPS or HEVC VPS/SPS/PPS).
    var data = Data()

    if isKeyframe,
       let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) {
        appendParameterSets(
            to: &data,
            formatDescription: formatDescription,
            codec: encoder.streamCodec
        )
    }
    
    // Extract encoded data
    if let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        
        CMBlockBufferGetDataPointer(
            dataBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &length,
            dataPointerOut: &dataPointer
        )
        
        if let pointer = dataPointer {
            var offset = 0
            
            while offset < length {
                // Read NAL unit length (4 bytes)
                var nalLength: UInt32 = 0
                memcpy(&nalLength, pointer + offset, 4)
                nalLength = CFSwapInt32BigToHost(nalLength)
                
                // Replace length with start code
                data.append(contentsOf: [0, 0, 0, 1])
                
                // Add NAL unit data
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
    }
    
    if !data.isEmpty {
        // Hop back to the encode owner queue before touching encoder state.
        let payload = data
        encoder.encoderQueue.async {
            encoder.callback?(payload)
        }
    }
}
