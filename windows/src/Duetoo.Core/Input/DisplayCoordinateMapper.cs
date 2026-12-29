namespace Duetoo.Core.Input;

public readonly record struct MonitorRect(int Left, int Top, int Right, int Bottom)
{
    public int Width => Right - Left;
    public int Height => Bottom - Top;
}

/// <summary>
/// Maps normalized <c>0..65535</c> tablet touch/pen coordinates onto signed Windows
/// monitor bounds (handling negative origins and mixed-DPI layouts).
/// </summary>
public static class DisplayCoordinateMapper
{
    public static (int X, int Y) MapNormalized16(ushort normX, ushort normY, MonitorRect rect)
    {
        var w = Math.Max(1, rect.Width - 1);
        var h = Math.Max(1, rect.Height - 1);
        var x = rect.Left + (int)Math.Round(normX / 65535.0 * w);
        var y = rect.Top + (int)Math.Round(normY / 65535.0 * h);
        return (x, y);
    }

    public static uint ScalePressureToWindowsInk(ushort pressure16) =>
        (uint)Math.Round(pressure16 / 65535.0 * 1024.0);
}
