using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace Duetoo.Windows.Platform.Display;

public sealed record MonitorBounds(int Left, int Top, int Right, int Bottom)
{
    public int Width => Right - Left;
    public int Height => Bottom - Top;
}

public sealed record DisplayInfo(
    string DeviceName,
    MonitorBounds Bounds,
    bool IsPrimary);

/// <summary>
/// Enumerates active Windows monitors using Win32 <c>EnumDisplayMonitors</c>
/// and <c>GetMonitorInfoW</c> (supports signed negative virtual desktop coordinates).
/// </summary>
[SupportedOSPlatform("windows10.0.19041.0")]
public static class DisplayCatalog
{
    private const uint MonitorInfoPrimary = 1;

    public static IReadOnlyList<DisplayInfo> EnumerateMonitors()
    {
        var list = new List<DisplayInfo>();
        MonitorEnumProc callback = (IntPtr hMonitor, IntPtr hdc, ref Rect rect, IntPtr data) =>
        {
            var info = new MonitorInfoEx { Size = Marshal.SizeOf<MonitorInfoEx>() };
            if (GetMonitorInfoW(hMonitor, ref info))
            {
                list.Add(new DisplayInfo(
                    info.DeviceName,
                    new MonitorBounds(info.Monitor.Left, info.Monitor.Top, info.Monitor.Right, info.Monitor.Bottom),
                    (info.Flags & MonitorInfoPrimary) != 0));
            }

            return true;
        };

        _ = EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, callback, IntPtr.Zero);
        return list;
    }

    private delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdc, ref Rect lprcMonitor, IntPtr dwData);

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct MonitorInfoEx
    {
        public int Size;
        public Rect Monitor;
        public Rect Work;
        public uint Flags;

        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string DeviceName;
    }

    [DllImport("user32.dll")]
    private static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumProc lpfnEnum, IntPtr dwData);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern bool GetMonitorInfoW(IntPtr hMonitor, ref MonitorInfoEx lpmi);
}
