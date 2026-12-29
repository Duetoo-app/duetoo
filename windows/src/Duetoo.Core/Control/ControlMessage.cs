using System.Buffers.Binary;
using System.Text;

namespace Duetoo.Core.Control;

[Flags]
public enum ControlFlags : byte
{
    None = 0,
    EndStream = 1,
    FlowControlled = 2,
    MustUnderstand = 4,
    Realtime = 8,
    KnownMask = 0x0F,
}

public static class CoreMessageType
{
    public const ushort Caps = 1;
    public const ushort Ping = 2;
    public const ushort Pong = 3;
    public const ushort Error = 4;
    public const ushort Credit = 5;
    public const ushort StreamReset = 6;
    public const ushort StreamClose = 7;
}

public enum ControlDecodeStatus
{
    Ok,
    UnsupportedRevision,
    Malformed,
}

public sealed record ControlDecodeResult(
    ControlDecodeStatus Status,
    ControlMessage? Message = null,
    byte Revision = 0);

public sealed record ControlMessage(
    ControlFlags Flags,
    ushort CapabilityId,
    ushort MessageType,
    uint StreamId,
    byte[] Body)
{
    public const byte HeaderVersion = 1;
    public const int HeaderSize = 10;
    public const int MaxPlaintext = 16_384;

    public byte[] Encode()
    {
        var output = new byte[HeaderSize + Body.Length];
        output[0] = HeaderVersion;
        output[1] = (byte)(Flags & ControlFlags.KnownMask);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(2), CapabilityId);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(4), MessageType);
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(6), StreamId);
        Body.CopyTo(output, HeaderSize);
        return output;
    }

    public static ControlDecodeResult Decode(ReadOnlySpan<byte> plaintext)
    {
        if (plaintext.Length < HeaderSize || plaintext.Length > MaxPlaintext)
        {
            return new ControlDecodeResult(ControlDecodeStatus.Malformed);
        }

        if (plaintext[0] != HeaderVersion)
        {
            return new ControlDecodeResult(ControlDecodeStatus.UnsupportedRevision, Revision: plaintext[0]);
        }

        var flags = (ControlFlags)(plaintext[1] & (byte)ControlFlags.KnownMask);
        var capId = BinaryPrimitives.ReadUInt16BigEndian(plaintext[2..4]);
        var msgType = BinaryPrimitives.ReadUInt16BigEndian(plaintext[4..6]);
        var streamId = BinaryPrimitives.ReadUInt32BigEndian(plaintext[6..10]);
        var body = plaintext[HeaderSize..].ToArray();
        return new ControlDecodeResult(
            ControlDecodeStatus.Ok,
            new ControlMessage(flags, capId, msgType, streamId, body));
    }
}

public sealed record ControlErrorBody(
    ushort Code,
    ushort RefCapability,
    ushort RefType,
    string Detail)
{
    public const int MaxDetailBytes = 64;

    public byte[] Encode()
    {
        var detailBytes = Encoding.UTF8.GetBytes(Detail);
        if (detailBytes.Length > MaxDetailBytes)
        {
            detailBytes = detailBytes[..MaxDetailBytes];
        }

        var output = new byte[7 + detailBytes.Length];
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(0), Code);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(2), RefCapability);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(4), RefType);
        output[6] = (byte)detailBytes.Length;
        detailBytes.CopyTo(output, 7);
        return output;
    }

    public static ControlErrorBody? Decode(ReadOnlySpan<byte> body)
    {
        if (body.Length < 7)
        {
            return null;
        }

        var len = body[6];
        if (len > MaxDetailBytes || body.Length != 7 + len)
        {
            return null;
        }

        return new ControlErrorBody(
            BinaryPrimitives.ReadUInt16BigEndian(body[0..2]),
            BinaryPrimitives.ReadUInt16BigEndian(body[2..4]),
            BinaryPrimitives.ReadUInt16BigEndian(body[4..6]),
            Encoding.UTF8.GetString(body[7..]));
    }
}
