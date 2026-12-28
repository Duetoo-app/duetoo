using System.Security.Cryptography;
using System.Text;
using Duetoo.Core.Protocol;

namespace Duetoo.Core.Features;

public enum ClipboardSyncMode
{
    Off,
    SendOnly,
    ReceiveOnly,
    Bidirectional,
}

/// <summary>
/// Pure clipboard sync policy for <c>0x0011 CLIPBOARD</c> (Spec 038):
/// per-device modes, UTF-8 byte cap, echo suppression, and dedupe.
/// </summary>
public sealed class ClipboardSyncPolicy
{
    public const ushort CapabilityId = ProtocolConstants.CapClipboard;
    public const int DefaultMaxBytes = 256 * 1024;
    public const string ExcludeFromMonitorFormat = "ExcludeClipboardContentFromMonitorProcessing";

    private readonly int _maxBytes;
    private byte[]? _lastHash;

    public ClipboardSyncMode Mode { get; set; } = ClipboardSyncMode.Off;

    public ClipboardSyncPolicy(int maxBytes = DefaultMaxBytes)
    {
        _maxBytes = Math.Max(1, maxBytes);
    }

    public bool ShouldSendOutbound(string text, bool excludedBySourceApp)
    {
        if (excludedBySourceApp || Mode is not (ClipboardSyncMode.SendOnly or ClipboardSyncMode.Bidirectional))
        {
            return false;
        }

        var bytes = Encoding.UTF8.GetBytes(text);
        if (bytes.Length == 0 || bytes.Length > _maxBytes)
        {
            return false;
        }

        var hash = SHA256.HashData(bytes);
        if (_lastHash is not null && CryptographicOperations.FixedTimeEquals(_lastHash, hash))
        {
            return false;
        }

        _lastHash = hash;
        return true;
    }

    public bool ShouldApplyInbound(string text)
    {
        if (Mode is not (ClipboardSyncMode.ReceiveOnly or ClipboardSyncMode.Bidirectional))
        {
            return false;
        }

        var bytes = Encoding.UTF8.GetBytes(text);
        if (bytes.Length == 0 || bytes.Length > _maxBytes)
        {
            return false;
        }

        // Record hash so Win32 WM_CLIPBOARDUPDATE echo is suppressed.
        _lastHash = SHA256.HashData(bytes);
        return true;
    }
}
