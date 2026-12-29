using System.Runtime.InteropServices;
using Duetoo.Core.Video;
using Duetoo.Windows.Platform.Display;
using H264Sharp;

namespace Duetoo.Windows.Platform.Capture;

/// <summary>
/// Real software Annex-B H.264 encoder powered by Cisco OpenH264 (<c>H264Sharp</c>).
/// Works on any Windows 10/11 PC or VM without vendor-specific GPU drivers.
/// </summary>
public sealed class OpenH264VideoEncoder : IVideoEncoder
{
    private H264Encoder? _encoder;
    private VideoEncoderConfig? _config;
    private bool _forceKeyframe = true;
    private int _frameCount;
    private int _keyframeEveryFrames = 150;

    public StreamCodec ActiveCodec => StreamCodec.Avc;

    public void Configure(VideoEncoderConfig config)
    {
        ArgumentNullException.ThrowIfNull(config);
        _encoder?.Dispose();

        _config = config;
        _keyframeEveryFrames = Math.Max(15, config.Fps * Math.Max(1, config.KeyframeIntervalSeconds));
        _forceKeyframe = true;
        _frameCount = 0;

        var encoder = new H264Encoder();
        var rc = encoder.Initialize(
            config.Width,
            config.Height,
            config.TargetBitrateBps,
            config.Fps,
            ConfigType.ScreenCaptureBasic);
        if (rc != 0)
        {
            encoder.Dispose();
            throw new InvalidOperationException($"OpenH264 Initialize failed with code {rc} ({config.Width}x{config.Height} @{config.Fps}fps).");
        }

        _encoder = encoder;
    }

    public void RequestKeyframe() => _forceKeyframe = true;

    public void UpdateTargetBitrate(int bps)
    {
        if (_config is not null)
        {
            _config = _config with { TargetBitrateBps = Math.Max(500_000, bps) };
        }
    }

    public EncodedVideoPacket? Encode(CapturedFrame frame)
    {
        ArgumentNullException.ThrowIfNull(frame);
        if (_encoder is null || _config is null)
        {
            throw new InvalidOperationException("Encoder must be configured before calling Encode.");
        }

        var isKeyframe = _forceKeyframe || (_frameCount % _keyframeEveryFrames == 0);
        if (isKeyframe)
        {
            _forceKeyframe = false;
            _encoder.ForceIntraFrame();
        }

        // Avoid copying the full frame buffer when already backed by a managed array (Wizzo L1).
        byte[] backing;
        int offset;
        if (MemoryMarshal.TryGetArray(frame.Buffer, out var segment) && segment.Array is not null)
        {
            backing = segment.Array;
            offset = segment.Offset;
        }
        else
        {
            backing = frame.Buffer.ToArray();
            offset = 0;
        }

        var handle = GCHandle.Alloc(backing, GCHandleType.Pinned);
        try
        {
            var ptr = IntPtr.Add(handle.AddrOfPinnedObject(), offset);
            var rgb = new RgbImage(ImageFormat.Bgra, frame.Width, frame.Height, ptr);
            if (!_encoder.Encode(rgb, out var encoded) || encoded is null || encoded.Length == 0)
            {
                return null;
            }

            var annexB = encoded.GetAllBytes();
            _frameCount++;
            return new EncodedVideoPacket(StreamCodec.Avc, isKeyframe, frame.TimestampTicks, annexB);
        }
        finally
        {
            handle.Free();
        }
    }

    public void Dispose()
    {
        _encoder?.Dispose();
        _encoder = null;
    }
}
