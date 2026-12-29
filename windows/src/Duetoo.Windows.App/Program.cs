using System.Diagnostics;
using System.IO;
using System.Reflection;
using Duetoo.Core.Protocol;
using Duetoo.Core.Testing;
using Duetoo.Windows.Platform;
using Duetoo.Windows.Platform.Capture;
using Duetoo.Windows.Platform.Display;

namespace Duetoo.Windows.App;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        var version = Assembly.GetExecutingAssembly().GetName().Version?.ToString() ?? "0.1.0";

        if (args.Contains("--version", StringComparer.OrdinalIgnoreCase))
        {
            Console.WriteLine($"Duetoo for Windows {version}");
            return 0;
        }

        if (args.Contains("--smoke-test", StringComparer.OrdinalIgnoreCase))
        {
            return RunSmokeTest(version);
        }

        if (args.Contains("--test-capture", StringComparer.OrdinalIgnoreCase))
        {
            return RunCaptureTest();
        }

        using var cts = new CancellationTokenSource();
        Console.CancelKeyPress += (_, e) =>
        {
            e.Cancel = true;
            cts.Cancel();
        };

        var runner = new HostSessionRunner();
        if (args.Contains("--headless", StringComparer.OrdinalIgnoreCase))
        {
            runner.RunAsync(cts.Token).GetAwaiter().GetResult();
            return 0;
        }

        var serverTask = Task.Run(() => runner.RunAsync(cts.Token), cts.Token);
        return TrayHostApp.Run(cts, serverTask);
    }

    private static int RunSmokeTest(string version)
    {
        Console.WriteLine($"[smoke-test] Duetoo for Windows {version}");
        Console.WriteLine($"[smoke-test] Magic={ProtocolConstants.Magic} Version={ProtocolConstants.ProtocolVersion} Port={ProtocolConstants.DefaultTcpPort}");
        Console.WriteLine($"[smoke-test] OS={PlatformInfo.OsDescription}");

        try
        {
            var fixturesDir = FixtureLocator.FindFixturesDirectory();
            var count = Directory.EnumerateFiles(fixturesDir, "*.json").Count();
            Console.WriteLine($"[smoke-test] Shared fixtures visible: {count} ({fixturesDir})");
        }
        catch (DirectoryNotFoundException)
        {
            Console.WriteLine("[smoke-test] Standalone mode (no repo fixtures directory nearby).");
        }

        Console.WriteLine("[smoke-test] PASS");
        return 0;
    }

    private static int RunCaptureTest()
    {
        var monitors = DisplayCatalog.EnumerateMonitors();
        var primary = monitors.FirstOrDefault(m => m.IsPrimary) ?? monitors.FirstOrDefault();
        if (primary is null)
        {
            Console.WriteLine("[capture-test] No active monitors found.");
            return 1;
        }

        using var capture = new WindowsGdiCapture(primary);
        var sw = Stopwatch.StartNew();
        var frame = capture.CaptureSingleFrame();
        sw.Stop();
        var span = frame.Buffer.Span;
        var hasNonZero = span.IndexOfAnyExcept((byte)0) >= 0;
        Console.WriteLine($"[capture-test] Monitor={primary.DeviceName} {frame.Width}x{frame.Height} bytes={frame.Buffer.Length} nonZero={hasNonZero} elapsed={sw.ElapsedMilliseconds}ms");
        return hasNonZero ? 0 : 1;
    }
}
