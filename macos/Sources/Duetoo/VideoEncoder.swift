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
        
        var session: VTCompressionSession?
        
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: kCMVideoCodecType_H264,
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
        
        // Configure session properties
        let properties: [(CFString, Any)] = [
            (kVTCompressionPropertyKey_RealTime, true),
            (kVTCompressionPropertyKey_ProfileLevel, profileLevel),
            (kVTCompressionPropertyKey_MaxKeyFrameInterval, expectedFrameRate),
            (kVTCompressionPropertyKey_AverageBitRate, 10_000_000), // 10 Mbps
            (kVTCompressionPropertyKey_ExpectedFrameRate, expectedFrameRate),
            (kVTCompressionPropertyKey_AllowFrameReordering, false),
        ]
        
        for (key, value) in properties {
            VTSessionSetProperty(session, key: key, value: value as CFTypeRef)
        }
        
        VTCompressionSessionPrepareToEncodeFrames(session)
        
        self.compressionSession = session
        print("Compression session created: \(width)x\(height)")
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
    
    // Extract SPS/PPS for keyframes
    var data = Data()
    
    if isKeyframe {
        if let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) {
            var spsCount = 0
            var ppsCount = 0
            var nalUnitHeaderLength: Int32 = 0
            var spsPointer: UnsafePointer<UInt8>?
            var spsSize = 0
            var ppsPointer: UnsafePointer<UInt8>?
            var ppsSize = 0
            
            // Get SPS
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                formatDescription,
                parameterSetIndex: 0,
                parameterSetPointerOut: &spsPointer,
                parameterSetSizeOut: &spsSize,
                parameterSetCountOut: &spsCount,
                nalUnitHeaderLengthOut: &nalUnitHeaderLength
            )
            
            // Get PPS
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                formatDescription,
                parameterSetIndex: 1,
                parameterSetPointerOut: &ppsPointer,
                parameterSetSizeOut: &ppsSize,
                parameterSetCountOut: &ppsCount,
                nalUnitHeaderLengthOut: nil
            )
            
            if let sps = spsPointer, let pps = ppsPointer {
                // Add SPS with start code
                data.append(contentsOf: [0, 0, 0, 1])
                data.append(sps, count: spsSize)
                
                // Add PPS with start code
                data.append(contentsOf: [0, 0, 0, 1])
                data.append(pps, count: ppsSize)
            }
        }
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
