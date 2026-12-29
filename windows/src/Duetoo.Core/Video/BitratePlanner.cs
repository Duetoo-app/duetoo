namespace Duetoo.Core.Video;

/// <summary>
/// Pure bitrate planning policy matching macOS <c>BitratePlan.swift</c>
/// and <c>protocol/fixtures/bitrate-plan.json</c>.
/// </summary>
public static class BitratePlanner
{
    public static int TargetBps(
        int pixelWidth,
        int pixelHeight,
        int fps,
        QualityPreset preset,
        LinkKind link,
        StreamCodec codec = StreamCodec.Avc)
    {
        var pixels = Math.Max(1, pixelWidth) * Math.Max(1, pixelHeight);
        var rate = Math.Max(1, fps);
        var bpp = preset.GetBitsPerPixel();
        if (codec == StreamCodec.Hevc)
        {
            bpp *= 0.70;
        }

        var raw = (double)pixels * rate * bpp * link.GetTargetMultiplier();
        var clamped = Math.Min(link.GetAbsoluteCeilingBps(), Math.Max(link.GetAbsoluteFloorBps(), raw));
        return (int)Math.Round(clamped);
    }

    public static int TargetBytesPerSecond(int averageBps) =>
        Math.Max(1, averageBps / 8);
}
