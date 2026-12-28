using Duetoo.Core.Video;

namespace Duetoo.Windows.Platform.Display;

public sealed record CapturedFrame(
    int Width,
    int Height,
    long TimestampTicks,
    ReadOnlyMemory<byte> Buffer);

public sealed record EncodedVideoPacket(
    StreamCodec Codec,
    bool IsKeyframe,
    long TimestampTicks,
    ReadOnlyMemory<byte> AnnexBPayload);

public sealed record VideoEncoderConfig(
    int Width,
    int Height,
    int Fps,
    int TargetBitrateBps,
    int KeyframeIntervalSeconds,
    StreamCodec Codec);

public interface IScreenCaptureSession : IDisposable
{
    DisplayInfo TargetMonitor { get; }
    bool IsRunning { get; }
    Task StartAsync(Func<CapturedFrame, ValueTask> onFrame, CancellationToken cancellationToken);
    void Stop();
}

public interface IVideoEncoder : IDisposable
{
    StreamCodec ActiveCodec { get; }
    void Configure(VideoEncoderConfig config);
    void RequestKeyframe();
    void UpdateTargetBitrate(int bps);
    EncodedVideoPacket? Encode(CapturedFrame frame);
}
