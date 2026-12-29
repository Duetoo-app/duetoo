namespace Duetoo.Core.Video;

public enum QualityPreset
{
    Energy,
    Balanced,
    Sharp,
}

public enum LinkKind
{
    Usb,
    Wifi,
}

public enum StreamCodec
{
    Avc,
    Hevc,
}

public static class QualityPresetExtensions
{
    public const byte HevcProfileIdc = 0x80;

    public static double GetBitsPerPixel(this QualityPreset preset) => preset switch
    {
        QualityPreset.Energy => 0.06,
        QualityPreset.Balanced => 0.09,
        QualityPreset.Sharp => 0.12,
        _ => throw new ArgumentOutOfRangeException(nameof(preset)),
    };

    public static int GetLongEdgeCap(this QualityPreset preset) => preset switch
    {
        QualityPreset.Energy => 1920,
        QualityPreset.Balanced => 2560,
        QualityPreset.Sharp => 3840,
        _ => throw new ArgumentOutOfRangeException(nameof(preset)),
    };

    public static int GetAbsoluteCeilingBps(this LinkKind link) => link switch
    {
        LinkKind.Usb => 35_000_000,
        LinkKind.Wifi => 20_000_000,
        _ => throw new ArgumentOutOfRangeException(nameof(link)),
    };

    public static int GetAbsoluteFloorBps(this LinkKind link) => link switch
    {
        LinkKind.Usb => 8_000_000,
        LinkKind.Wifi => 5_000_000,
        _ => throw new ArgumentOutOfRangeException(nameof(link)),
    };

    public static double GetTargetMultiplier(this LinkKind link) => link switch
    {
        LinkKind.Usb => 1.0,
        LinkKind.Wifi => 0.75,
        _ => throw new ArgumentOutOfRangeException(nameof(link)),
    };
}
