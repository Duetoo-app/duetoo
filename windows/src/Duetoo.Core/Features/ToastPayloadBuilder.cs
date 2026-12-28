using System.Security;
using Duetoo.Core.Protocol;

namespace Duetoo.Core.Features;

/// <summary>
/// Builds safe Windows Toast XML payloads and validates untrusted Android notification icons
/// for <c>0x0020 NOTIFICATIONS</c> (Spec 039).
/// </summary>
public static class ToastPayloadBuilder
{
    public const ushort CapabilityId = ProtocolConstants.CapNotifications;
    public const int MaxIconBytes = 128 * 1024;
    public const int MaxTextLength = 256;

    public static string BuildXml(string appLabel, string title, string body, string? iconFileUri = null)
    {
        var safeApp = EscapeAndTruncate(appLabel, 64);
        var safeTitle = EscapeAndTruncate(title, MaxTextLength);
        var safeBody = EscapeAndTruncate(body, MaxTextLength);
        var imageXml = string.IsNullOrWhiteSpace(iconFileUri)
            ? string.Empty
            : $"<image placement=\"appLogoOverride\" src=\"{SecurityElement.Escape(iconFileUri)}\"/>";

        return $"<toast><visual><binding template=\"ToastGeneric\">{imageXml}<text>{safeTitle}</text><text>{safeBody}</text><text placement=\"attribution\">{safeApp}</text></binding></visual></toast>";
    }

    public static bool IsValidIconBytes(ReadOnlySpan<byte> data)
    {
        if (data.Length < 12 || data.Length > MaxIconBytes)
        {
            return false;
        }

        // PNG: 89 50 4E 47 0D 0A 1A 0A
        var isPng = data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47;
        // JPEG: FF D8 FF
        var isJpeg = data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF;
        // WebP: RIFF....WEBP
        var isWebp = data[0] == (byte)'R' && data[1] == (byte)'I' && data[2] == (byte)'F' && data[3] == (byte)'F'
            && data[8] == (byte)'W' && data[9] == (byte)'E' && data[10] == (byte)'B' && data[11] == (byte)'P';

        return isPng || isJpeg || isWebp;
    }

    private static string EscapeAndTruncate(string value, int maxChars)
    {
        var safe = value ?? string.Empty;
        if (safe.Length > maxChars)
        {
            safe = safe[..maxChars];
        }

        return SecurityElement.Escape(safe) ?? string.Empty;
    }
}
