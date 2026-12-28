using System.Reflection;
using Duetoo.Core.Protocol;
using Duetoo.Core.Testing;
using Duetoo.Windows.Platform;

namespace Duetoo.Windows.App;

internal static class Program
{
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

        Console.WriteLine($"Duetoo for Windows {version} (Spec 032 scaffold)");
        Console.WriteLine($"OS: {PlatformInfo.OsDescription}");
        Console.WriteLine($"Protocol: {ProtocolConstants.Magic} v{ProtocolConstants.ProtocolVersion} (TCP {ProtocolConstants.DefaultTcpPort})");
        Console.WriteLine($"DNS-SD available: {PlatformInfo.SupportsDnsServiceRegister}");
        Console.WriteLine($"Windows 11 Virtual Camera available: {PlatformInfo.SupportsVirtualCamera}");
        return 0;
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
            // Expected when running the published standalone executable outside the repo checkout.
            Console.WriteLine("[smoke-test] Standalone mode (no repo fixtures directory nearby).");
        }

        Console.WriteLine("[smoke-test] PASS");
        return 0;
    }
}
