using System.Buffers.Binary;
using System.Text;

namespace Duetoo.Core.Wire;

public enum DautFrameType : byte
{
    Ident = 0x01,
    Reveal = 0x02,
    Proof = 0x03,
    QrProof = 0x04,
    DisplayMode = 0x0C,
    CryptoOn = 0x0D,
    KeyOffer = 0x0E,
    Abort = 0x0F,
    KeyConfirm = 0x10,
    Offer = 0x11,
    Accept = 0x12,
    Challenge = 0x13,
    AuthOk = 0x14,
    PermissionUpdate = 0x15,
    SessionEnd = 0x16,
}

public sealed record DautFrame(DautFrameType Type, byte[] Payload);

public enum DautDecodeStatus
{
    NeedMore,
    Ready,
    Reject,
}

public sealed record DautDecodeResult(
    DautDecodeStatus Status,
    DautFrame? Frame = null,
    int Consumed = 0);

public sealed record IdentPayload(
    byte[] DeviceId,
    byte[] DevicePub,
    byte[] NonceC,
    byte[] Commit,
    string Name);

public sealed record RevealPayload(byte[] EphC, byte[] SignatureC);

public static class AuthFrameWire
{
    public const uint Magic = 0x44415554; // "DAUT"
    public const int MaxPayload = 512;

    public static byte[] Encode(DautFrame frame)
    {
        ArgumentNullException.ThrowIfNull(frame);
        if (frame.Payload.Length > MaxPayload)
        {
            throw new ArgumentException($"DAUT payload exceeds {MaxPayload} bytes.", nameof(frame));
        }

        var output = new byte[7 + frame.Payload.Length];
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(0), Magic);
        output[4] = (byte)frame.Type;
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(5), (ushort)frame.Payload.Length);
        frame.Payload.CopyTo(output, 7);
        return output;
    }

    public static DautDecodeResult Decode(ReadOnlySpan<byte> data)
    {
        if (data.Length < 4)
        {
            return new DautDecodeResult(DautDecodeStatus.NeedMore);
        }

        if (BinaryPrimitives.ReadUInt32BigEndian(data[0..4]) != Magic)
        {
            return new DautDecodeResult(DautDecodeStatus.Reject);
        }

        if (data.Length < 7)
        {
            return new DautDecodeResult(DautDecodeStatus.NeedMore);
        }

        var typeRaw = data[4];
        var len = BinaryPrimitives.ReadUInt16BigEndian(data[5..7]);
        if (len > MaxPayload)
        {
            return new DautDecodeResult(DautDecodeStatus.Reject);
        }

        if (data.Length < 7 + len)
        {
            return new DautDecodeResult(DautDecodeStatus.NeedMore);
        }

        if (!Enum.IsDefined(typeof(DautFrameType), typeRaw))
        {
            return new DautDecodeResult(DautDecodeStatus.Reject);
        }

        return new DautDecodeResult(
            DautDecodeStatus.Ready,
            new DautFrame((DautFrameType)typeRaw, data[7..(7 + len)].ToArray()),
            7 + len);
    }

    public static IdentPayload? DecodeIdent(ReadOnlySpan<byte> payload)
    {
        const int fixedLen = 16 + 65 + 32 + 32 + 1;
        if (payload.Length < fixedLen)
        {
            return null;
        }

        var offset = 0;
        var deviceId = payload[offset..(offset + 16)].ToArray(); offset += 16;
        var devicePub = payload[offset..(offset + 65)].ToArray(); offset += 65;
        var nonceC = payload[offset..(offset + 32)].ToArray(); offset += 32;
        var commit = payload[offset..(offset + 32)].ToArray(); offset += 32;
        var nameLen = payload[offset++];
        if (nameLen > 32 || payload.Length != offset + nameLen)
        {
            return null;
        }

        var name = Encoding.UTF8.GetString(payload[offset..(offset + nameLen)]);
        return new IdentPayload(deviceId, devicePub, nonceC, commit, name);
    }

    public static byte[] EncodeOffer(
        ReadOnlySpan<byte> hostId,
        ReadOnlySpan<byte> hostPub,
        ReadOnlySpan<byte> nonceH,
        ReadOnlySpan<byte> ephH,
        string hostName,
        byte pairingTtlSeconds = 60)
    {
        var nameBytes = TruncateUtf8(hostName, 32);

        var output = new byte[16 + 65 + 32 + 65 + 1 + 1 + nameBytes.Length];
        var offset = 0;
        hostId.CopyTo(output.AsSpan(offset)); offset += 16;
        hostPub.CopyTo(output.AsSpan(offset)); offset += 65;
        nonceH.CopyTo(output.AsSpan(offset)); offset += 32;
        ephH.CopyTo(output.AsSpan(offset)); offset += 65;
        output[offset++] = pairingTtlSeconds;
        output[offset++] = (byte)nameBytes.Length;
        nameBytes.CopyTo(output, offset);
        return output;
    }

    private static byte[] TruncateUtf8(string value, int maxBytes)
    {
        if (string.IsNullOrEmpty(value))
        {
            return [];
        }

        using var ms = new MemoryStream(maxBytes);
        foreach (var rune in value.EnumerateRunes())
        {
            Span<byte> tmp = stackalloc byte[4];
            var written = rune.EncodeToUtf8(tmp);
            if (ms.Length + written > maxBytes)
            {
                break;
            }

            ms.Write(tmp[..written]);
        }

        return ms.ToArray();
    }

    public static RevealPayload? DecodeReveal(ReadOnlySpan<byte> payload)
    {
        if (payload.Length != 65 + 64)
        {
            return null;
        }

        return new RevealPayload(payload[..65].ToArray(), payload[65..].ToArray());
    }

    public static byte[] EncodeAccept(
        ReadOnlySpan<byte> acceptMac,
        ReadOnlySpan<byte> hostSig,
        byte permission,
        bool trusted)
    {
        var output = new byte[32 + 64 + 2];
        acceptMac.CopyTo(output.AsSpan(0));
        hostSig.CopyTo(output.AsSpan(32));
        output[96] = permission;
        output[97] = (byte)(trusted ? 1 : 0);
        return output;
    }

    public static byte[] EncodeChallenge(
        ReadOnlySpan<byte> hostId,
        ReadOnlySpan<byte> nonceH,
        ReadOnlySpan<byte> hostReauthSig)
    {
        var output = new byte[16 + 32 + 64];
        hostId.CopyTo(output.AsSpan(0));
        nonceH.CopyTo(output.AsSpan(16));
        hostReauthSig.CopyTo(output.AsSpan(48));
        return output;
    }

    public static byte[] EncodeKeyOffer(ReadOnlySpan<byte> ephH, ReadOnlySpan<byte> sig)
    {
        var output = new byte[65 + 64];
        ephH.CopyTo(output.AsSpan(0));
        sig.CopyTo(output.AsSpan(65));
        return output;
    }

    public static byte[] EncodeAuthOk(byte permission, bool trusted = true) =>
        [permission, (byte)(trusted ? 1 : 0)];
}
