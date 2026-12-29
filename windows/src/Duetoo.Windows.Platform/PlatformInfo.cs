using System.Runtime.Versioning;

namespace Duetoo.Windows.Platform;

/// <summary>
/// Runtime environment inspection helpers for Windows host capabilities.
/// </summary>
[SupportedOSPlatform("windows10.0.19041.0")]
public static class PlatformInfo
{
    /// <summary>
    /// Windows 11 builds start at 22000 (required for <c>IMFVirtualCamera</c> in Spec 042).
    /// </summary>
    public const int Windows11MinBuild = 22000;

    public static string OsDescription =>
        $"Windows {Environment.OSVersion.Version}";

    public static bool SupportsVirtualCamera =>
        OperatingSystem.IsWindowsVersionAtLeast(10, 0, Windows11MinBuild);

    public static bool SupportsDnsServiceRegister =>
        OperatingSystem.IsWindowsVersionAtLeast(10, 0, 18362);
}
