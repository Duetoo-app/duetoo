# Technical Documentation

## Architecture Overview

```
┌─────────────────────────────────────────┐
│           macOS Application             │
│                                         │
│  ┌────────────────────────────────┐    │
│  │  VirtualDisplayManager         │    │
│  │  (CGVirtualDisplay)            │    │
│  └───────────┬────────────────────┘    │
│              │                          │
│  ┌───────────▼────────────────────┐    │
│  │  ScreenCaptureManager          │    │
│  │  (ScreenCaptureKit)            │    │
│  └───────────┬────────────────────┘    │
│              │ CMSampleBuffer           │
│  ┌───────────▼────────────────────┐    │
│  │  VideoEncoder                  │    │
│  │  (VideoToolbox H.264)          │    │
│  └───────────┬────────────────────┘    │
│              │ H.264 NAL units          │
│  ┌───────────▼────────────────────┐    │
│  │  NetworkServer                 │    │
│  │  (TCP/WebSocket, Bonjour)      │    │
│  └───────────┬────────────────────┘    │
│              │                          │
│  ┌───────────▼────────────────────┐    │
│  │  TouchInjector                 │    │
│  │  (CGEvent)                     │    │
│  └────────────────────────────────┘    │
└─────────────┬───────────────────────────┘
              │
              │ TCP/IP (Wi-Fi or USB)
              │
┌─────────────▼───────────────────────────┐
│         Android Application             │
│                                         │
│  ┌────────────────────────────────┐    │
│  │  NetworkClient                 │    │
│  │  (TCP Socket)                  │    │
│  └───────────┬────────────────────┘    │
│              │ H.264 NAL units          │
│  ┌───────────▼────────────────────┐    │
│  │  VideoDecoder                  │    │
│  │  (MediaCodec)                  │    │
│  └───────────┬────────────────────┘    │
│              │ YUV frames               │
│  ┌───────────▼────────────────────┐    │
│  │  SurfaceView                   │    │
│  │  (Display)                     │    │
│  └────────────────────────────────┘    │
│                                         │
│  ┌────────────────────────────────┐    │
│  │  TouchHandler                  │    │
│  │  (MotionEvent → TouchEvent)    │    │
│  └───────────┬────────────────────┘    │
│              │                          │
└──────────────┴──────────────────────────┘
```

## Component Details

### macOS Components

#### VirtualDisplayManager
- **Purpose:** Creates a virtual extended display using private CGVirtualDisplay API
- **API Used:** CGVirtualDisplay (private, undocumented)
- **Resolution:** Configurable (2560×1600 native, 1280×800 HiDPI)
- **Notes:** 
  - Private API may break in future macOS versions
  - Alternative: Use screen mirroring if virtual display fails
  - Requires macOS 14+

#### ScreenCaptureManager
- **Purpose:** Captures frames from the virtual display
- **API Used:** ScreenCaptureKit (public, macOS 12.3+)
- **Frame Rate:** Up to 60 FPS (configurable)
- **Format:** NV12 (YUV 4:2:0)
- **Notes:**
  - Requires Screen Recording permission
  - Very efficient, hardware-accelerated
  - Provides CMSampleBuffer with CVPixelBuffer

#### VideoEncoder
- **Purpose:** Encodes captured frames to H.264
- **API Used:** VideoToolbox (public, hardware-accelerated)
- **Codec:** H.264/AVC
- **Profile:** High Profile
- **Bitrate:** 10 Mbps (configurable)
- **Format:** Annex-B (start codes: 0x00000001)
- **Notes:**
  - SPS/PPS sent with every keyframe
  - Keyframe interval: 60 frames (1 second @ 60 FPS)
  - Real-time encoding mode enabled
  - No frame reordering

#### NetworkServer
- **Purpose:** Streams video and receives touch events
- **Protocol:** TCP (plain, no TLS in MVP)
- **Port:** 7100 (default)
- **Frame Format:**
  ```
  Magic: 4 bytes (0x56494446 = "VIDF")
  Size:  4 bytes (big-endian uint32)
  Data:  N bytes (H.264 NAL units with start codes)
  ```
- **Touch Format:**
  ```
  Type:     1 byte (0=down, 1=move, 2=up, 3=scroll)
  X:        4 bytes (big-endian float, normalized 0-1)
  Y:        4 bytes (big-endian float, normalized 0-1)
  Pressure: 4 bytes (big-endian float, 0-1)
  ```
- **Notes:**
  - Uses Apple's Network framework
  - Supports multiple concurrent connections
  - No authentication in MVP (assume trusted LAN)

#### TouchInjector
- **Purpose:** Converts tablet touch to Mac mouse events
- **API Used:** CGEvent (public)
- **Mapping:**
  - Single tap → Left mouse click
  - Drag → Left mouse drag
  - Two-finger → Scroll wheel
- **Coordinates:** Converted from normalized (0-1) to display pixels
- **Notes:**
  - Requires Accessibility permission
  - Events posted to CGHIDEventTap
  - Only affects virtual display area

#### DiscoveryService
- **Purpose:** Advertises service on local network
- **Protocol:** Bonjour/mDNS
- **Service Type:** `_tabletdisplay._tcp`
- **API Used:** Network framework NWListener with Bonjour service

### Android Components

#### NetworkClient
- **Purpose:** Connects to Mac and handles video/touch I/O
- **Protocol:** TCP socket
- **Connection:** Direct IP or via USB (adb reverse)
- **Notes:**
  - Blocking I/O on background thread
  - Reconnection not implemented in MVP
  - Thread-safe touch sending

#### VideoDecoder
- **Purpose:** Decodes H.264 to YUV frames
- **API Used:** MediaCodec (public)
- **Codec:** H.264/AVC (video/avc)
- **Output:** YUV420 flexible format
- **Surface:** Renders directly to SurfaceView
- **Notes:**
  - Hardware-accelerated
  - Configures on first SPS/PPS
  - Extracts SPS/PPS from Annex-B stream
  - Assumes 2560×1600 resolution (could parse from SPS)

#### TouchHandler
- **Purpose:** Converts Android MotionEvents to protocol
- **Events:**
  - ACTION_DOWN → TouchEvent.DOWN
  - ACTION_MOVE → TouchEvent.MOVE
  - ACTION_UP → TouchEvent.UP
  - Multi-touch → TouchEvent.SCROLL
- **Coordinates:** Normalized to 0-1 based on view size
- **Pressure:** Available for stylus (default 1.0)

#### DiscoveryService
- **Purpose:** Finds Mac via mDNS
- **API Used:** NsdManager (public)
- **Service Type:** `_tabletdisplay._tcp`
- **Timeout:** 5 seconds
- **Notes:**
  - Works without Google Play Services
  - Returns list of discovered hosts

## Protocol Specification

### Video Stream

**Transport:** TCP, port 7100

**Frame Packet:**
```
+--------+--------+--------+--------+--------+--------+
| Magic (4 bytes, "VIDF")  | Size (4 bytes)  | Data  |
+--------+--------+--------+--------+--------+--------+
```

**Video Format:**
- Codec: H.264/AVC
- Profile: High Profile, Level 4.0+
- Encapsulation: Annex-B (NAL units with 0x00000001 start codes)
- SPS/PPS: Sent before each keyframe
- Keyframe Interval: 60 frames (1 second @ 60 FPS)

**Typical Frame:**
```
00 00 00 01 67 ... (SPS)
00 00 00 01 68 ... (PPS)
00 00 00 01 65 ... (IDR slice)
```

### Touch Events

**Transport:** Same TCP connection

**Touch Packet:**
```
+------+------+------+------+------+------+------+------+------+------+------+------+------+
| Type |     X (float)      |     Y (float)      | Pressure (float)  |
|  1B  |       4B           |       4B           |       4B          |
+------+------+------+------+------+------+------+------+------+------+------+------+------+
```

**Type Values:**
- 0: Touch down
- 1: Touch move
- 2: Touch up
- 3: Scroll

**Coordinates:**
- Normalized: 0.0 = left/top, 1.0 = right/bottom
- Float precision for sub-pixel accuracy

## Performance Considerations

### Latency Budget

Target: < 50ms glass-to-glass latency

Breakdown:
- Capture: 5-10ms (depends on frame rate)
- Encode: 5-10ms (hardware accelerated)
- Network: 1-5ms (LAN), 10-20ms (USB overhead)
- Decode: 5-10ms (hardware accelerated)
- Display: 16ms (60 Hz display)

**Total: 32-71ms** (acceptable for general use)

### Bandwidth

At 2560×1600 @ 60 FPS:
- Raw: 2560 × 1600 × 1.5 (YUV420) × 60 = ~368 MB/s
- H.264 @ 10 Mbps: 1.25 MB/s
- Compression: ~295:1

**Network Requirements:**
- Wi-Fi: 10+ Mbps (easily achievable on 802.11n+)
- USB: Limited by TCP overhead, not bandwidth

### CPU/GPU Usage

**macOS:**
- Screen Capture: Negligible (ScreenCaptureKit is very efficient)
- Encoding: ~5-10% CPU (VideoToolbox uses GPU)

**Android:**
- Decoding: ~5-10% CPU (MediaCodec uses GPU)
- Rendering: Negligible (direct to surface)

## Security Considerations

⚠️ **MVP has minimal security:**

1. **No encryption** - Video and touch data sent in plaintext
2. **No authentication** - Any client can connect
3. **No authorization** - Assumes trusted LAN

**Future improvements:**
- TLS for encryption
- Pre-shared key or pairing flow
- Certificate pinning
- mDNS-SD TXT record for capabilities

**Current assumption:** Home/office LAN is trusted

## Known Limitations

1. **Private API** - CGVirtualDisplay may break in future macOS
2. **Resolution** - Hardcoded to MatePad 11 dimensions
3. **Single client** - Only one tablet supported (server accepts multiple but not tested)
4. **No audio** - Video only
5. **No clipboard** - Copy/paste not implemented
6. **No file transfer** - Drag/drop not implemented
7. **Wi-Fi only discovery** - Bonjour requires same subnet
8. **No error recovery** - Connection failures require restart

## Testing Checklist

- [ ] Virtual display appears in System Settings > Displays
- [ ] Screen capture starts without errors
- [ ] H.264 encoding produces valid stream
- [ ] Network server accepts connections
- [ ] Video appears on tablet (correctly decoded)
- [ ] Touch events reach Mac
- [ ] Touch coordinates map correctly
- [ ] Latency is acceptable (< 100ms perceived)
- [ ] USB mode works with adb reverse
- [ ] Auto-discovery finds Mac

## Debug Tips

### macOS

**Check virtual display:**
```bash
system_profiler SPDisplaysDataType
```

**Check network:**
```bash
lsof -i TCP:7100
```

**Check permissions:**
```bash
tccutil print com.apple.TCC
```

### Android

**Check video decoder:**
```kotlin
val codecList = MediaCodecList(MediaCodecList.REGULAR_CODECS)
val decoders = codecList.getDecoderInfos(MediaFormat.MIMETYPE_VIDEO_AVC)
```

**Check network:**
```bash
adb shell netstat | grep 7100
```

**Check logcat:**
```bash
adb logcat | grep TabletDisplay
```

## References

- [ScreenCaptureKit Documentation](https://developer.apple.com/documentation/screencapturekit)
- [VideoToolbox Documentation](https://developer.apple.com/documentation/videotoolbox)
- [MediaCodec Documentation](https://developer.android.com/reference/android/media/MediaCodec)
- [H.264 Annex-B Format](https://www.rfc-editor.org/rfc/rfc6184)
