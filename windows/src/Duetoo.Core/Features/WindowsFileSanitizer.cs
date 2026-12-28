using Duetoo.Core.Protocol;

namespace Duetoo.Core.Features;

/// <summary>
/// Windows-safe filename sanitizer and collision resolver for <c>0x0010 FILE_TRANSFER</c> (Spec 037).
/// Strips path traversal, invalid NTFS characters, trailing dots/spaces, and reserved DOS device names.
/// </summary>
public static class WindowsFileSanitizer
{
    public const ushort CapabilityId = ProtocolConstants.CapFileTransfer;

    private static readonly HashSet<string> ReservedNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "CON", "PRN", "AUX", "NUL",
        "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
    };

    private static readonly HashSet<char> InvalidChars =
    [
        '<', '>', ':', '"', '/', '\\', '|', '?', '*',
    ];

    public static string DefaultReceiveDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads", "Duetoo");

    public static string SanitizeFileName(string rawName)
    {
        if (string.IsNullOrWhiteSpace(rawName))
        {
            return "file";
        }

        // Strip directory separators from both Windows and POSIX senders.
        var lastSlash = Math.Max(rawName.LastIndexOf('/'), rawName.LastIndexOf('\\'));
        var baseName = lastSlash >= 0 ? rawName[(lastSlash + 1)..] : rawName;

        var chars = baseName.Select(c => InvalidChars.Contains(c) || c < 0x20 ? '_' : c).ToArray();
        var cleaned = new string(chars).Trim().TrimEnd('.', ' ');
        if (string.IsNullOrWhiteSpace(cleaned) || cleaned is "." or "..")
        {
            return "file";
        }

        var stem = Path.GetFileNameWithoutExtension(cleaned);
        var ext = Path.GetExtension(cleaned);
        if (ReservedNames.Contains(stem))
        {
            cleaned = $"_{stem}{ext}";
        }

        return cleaned.Length > 200 ? cleaned[..200] : cleaned;
    }

    public static string ResolveUniquePath(string targetDirectory, string rawName)
    {
        var safeName = SanitizeFileName(rawName);
        var candidate = Path.Combine(targetDirectory, safeName);
        if (!File.Exists(candidate))
        {
            return candidate;
        }

        var stem = Path.GetFileNameWithoutExtension(safeName);
        var ext = Path.GetExtension(safeName);
        for (var i = 1; i < 10_000; i++)
        {
            candidate = Path.Combine(targetDirectory, $"{stem} ({i}){ext}");
            if (!File.Exists(candidate))
            {
                return candidate;
            }
        }

        return Path.Combine(targetDirectory, $"{stem}_{Guid.NewGuid():N}{ext}");
    }
}
