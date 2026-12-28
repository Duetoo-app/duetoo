using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using Duetoo.Windows.Platform.Display;

namespace Duetoo.Windows.Platform.Capture;

/// <summary>
/// Universal Win32 GDI desktop capture adapter (works on every Windows 10/11 PC and VM
/// with zero virtual-display driver or GPU-specific dependencies).
/// Produces top-down BGRA32 frames of the target monitor.
/// </summary>
[SupportedOSPlatform("windows10.0.19041.0")]
public sealed class WindowsGdiCapture : IScreenCaptureSession
{
    private const int Srccopy = 0x00CC0020;
    private const int CaptureBlt = 0x40000000;
    private readonly int _targetFps;
    private volatile bool _running;

    public DisplayInfo TargetMonitor { get; }
    public bool IsRunning => _running;

    public WindowsGdiCapture(DisplayInfo targetMonitor, int targetFps = 30)
    {
        TargetMonitor = targetMonitor ?? throw new ArgumentNullException(nameof(targetMonitor));
        _targetFps = Math.Clamp(targetFps, 1, 60);
    }

    public CapturedFrame CaptureSingleFrame()
    {
        var width = Math.Max(2, TargetMonitor.Bounds.Width & ~1);
        var height = Math.Max(2, TargetMonitor.Bounds.Height & ~1);
        var buffer = new byte[width * height * 4];

        var screenDc = GetDC(IntPtr.Zero);
        if (screenDc == IntPtr.Zero)
        {
            throw new InvalidOperationException("GetDC failed.");
        }

        var memDc = CreateCompatibleDC(screenDc);
        var bitmap = IntPtr.Zero;
        var oldObj = IntPtr.Zero;
        try
        {
            bitmap = CreateCompatibleBitmap(screenDc, width, height);
            oldObj = SelectObject(memDc, bitmap);
            if (!BitBlt(
                memDc,
                0,
                0,
                width,
                height,
                screenDc,
                TargetMonitor.Bounds.Left,
                TargetMonitor.Bounds.Top,
                Srccopy | CaptureBlt))
            {
                throw new InvalidOperationException($"BitBlt failed (Win32 error {Marshal.GetLastWin32Error()}).");
            }

            var bmi = new BitmapInfo
            {
                Header = new BitmapInfoHeader
                {
                    Size = Marshal.SizeOf<BitmapInfoHeader>(),
                    Width = width,
                    Height = -height, // top-down DIB
                    Planes = 1,
                    BitCount = 32,
                    Compression = 0, // BI_RGB
                },
            };

            var copied = GetDIBits(memDc, bitmap, 0, (uint)height, buffer, ref bmi, 0);
            if (copied == 0)
            {
                throw new InvalidOperationException($"GetDIBits failed (Win32 error {Marshal.GetLastWin32Error()}).");
            }

            return new CapturedFrame(width, height, Stopwatch.GetTimestamp(), buffer);
        }
        finally
        {
            if (oldObj != IntPtr.Zero)
            {
                _ = SelectObject(memDc, oldObj);
            }

            if (bitmap != IntPtr.Zero)
            {
                _ = DeleteObject(bitmap);
            }

            if (memDc != IntPtr.Zero)
            {
                _ = DeleteDC(memDc);
            }

            _ = ReleaseDC(IntPtr.Zero, screenDc);
        }
    }

    public async Task StartAsync(Func<CapturedFrame, ValueTask> onFrame, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(onFrame);
        _running = true;
        var interval = TimeSpan.FromMilliseconds(1000.0 / _targetFps);
        using var timer = new PeriodicTimer(interval);
        try
        {
            while (!cancellationToken.IsCancellationRequested &&
                   await timer.WaitForNextTickAsync(cancellationToken).ConfigureAwait(false))
            {
                var frame = CaptureSingleFrame();
                await onFrame(frame).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException)
        {
            // Clean shutdown.
        }
        finally
        {
            _running = false;
        }
    }

    public void Stop() => _running = false;

    public void Dispose() => Stop();

    [StructLayout(LayoutKind.Sequential)]
    private struct BitmapInfoHeader
    {
        public int Size;
        public int Width;
        public int Height;
        public ushort Planes;
        public ushort BitCount;
        public uint Compression;
        public uint SizeImage;
        public int XPelsPerMeter;
        public int YPelsPerMeter;
        public uint ClrUsed;
        public uint ClrImportant;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BitmapInfo
    {
        public BitmapInfoHeader Header;
        public uint Colors;
    }

    [DllImport("user32.dll")]
    private static extern IntPtr GetDC(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);

    [DllImport("gdi32.dll")]
    private static extern IntPtr CreateCompatibleDC(IntPtr hdc);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteDC(IntPtr hdc);

    [DllImport("gdi32.dll")]
    private static extern IntPtr CreateCompatibleBitmap(IntPtr hdc, int nWidth, int nHeight);

    [DllImport("gdi32.dll")]
    private static extern IntPtr SelectObject(IntPtr hdc, IntPtr hgdiobj);

    [DllImport("gdi32.dll")]
    private static extern bool DeleteObject(IntPtr hObject);

    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern bool BitBlt(
        IntPtr hdcDest, int nXDest, int nYDest, int nWidth, int nHeight,
        IntPtr hdcSrc, int nXSrc, int nYSrc, int dwRop);

    [DllImport("gdi32.dll", SetLastError = true)]
    private static extern int GetDIBits(
        IntPtr hdc, IntPtr hbmp, uint uStartScan, uint cScanLines,
        [Out] byte[] lpvBits, ref BitmapInfo lpbi, uint uUsage);
}
