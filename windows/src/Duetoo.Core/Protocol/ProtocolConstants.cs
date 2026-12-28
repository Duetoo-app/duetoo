namespace Duetoo.Core.Protocol;

/// <summary>
/// Platform-neutral wire protocol constants matching <c>windows/PROTOCOL_PARITY.md</c>
/// and the macOS/Android implementations.
/// </summary>
public static class ProtocolConstants
{
    public const string Magic = "DUET";
    public const int ProtocolVersion = 3;
    public const int DefaultTcpPort = 7100;
    public const string MdnsServiceType = "_duetoo._tcp.local";
    public const string TxtKeyDisplayName = "dn";
    public const string TxtKeyHostId = "id";
    public const string TxtKeyVersion = "v";

    // Spec 029 capability IDs
    public const ushort CapCore = 0x0001;
    public const ushort CapFileTransfer = 0x0010;
    public const ushort CapClipboard = 0x0011;
    public const ushort CapNotifications = 0x0020;
    public const ushort CapReverseCast = 0x0030;
    public const ushort CapReverseCastInput = 0x0031;
    public const ushort CapSharedKm = 0x0032;
    public const ushort CapWebcamMic = 0x0033;
    public const ushort CapPenStylus = 0x0034;
    public const ushort CapDeviceHub = 0x0040;
}
