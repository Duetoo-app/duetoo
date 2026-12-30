using System.Buffers.Binary;

namespace Duetoo.Core.Wire;

public sealed record AvcProfile(byte Profile, byte Level);

public sealed record HelloMessage(
    ushort Version,
    int WidthPx,
    int HeightPx,
    int DensityDpi,
    IReadOnlyList<AvcProfile> Profiles);

public sealed record HelloAck(
    ushort Version,
    ushort WidthPx,
    ushort HeightPx,
    byte Profile,
    byte Level,
    byte Fps);

public enum HelloDecodeStatus
{
    NeedMore,
    Rejected,
    Ready,
}

public sealed record HelloDecodeResult(
    HelloDecodeStatus Status,
    HelloMessage? Message = null,
    int Consumed = 0);

public static class HandshakeWire
{
    public const ushort ProtocolVersion = 3;
    public const uint HelloMagic = 0x48454C4F; // "HELO"
    public const uint AckMagic = 0x4841434B;   // "HACK"
    public const uint ErrorMagic = 0x48455252; // "HERR"
    public const ushort ErrUnsupportedVersion = 1;
    public const ushort ErrAuthRequired = 2;

    public static byte[] EncodeHello(HelloMessage hello)
    {
        ArgumentNullException.ThrowIfNull(hello);
        var count = Math.Min(hello.Profiles.Count, 255);
        var output = new byte[13 + (count * 2)];
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(0), HelloMagic);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(4), hello.Version);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(6), (ushort)Math.Clamp(hello.WidthPx, 0, ushort.MaxValue));
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(8), (ushort)Math.Clamp(hello.HeightPx, 0, ushort.MaxValue));
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(10), (ushort)Math.Clamp(hello.DensityDpi, 0, ushort.MaxValue));
        output[12] = (byte)count;
        for (var i = 0; i < count; i++)
        {
            output[13 + (i * 2)] = hello.Profiles[i].Profile;
            output[14 + (i * 2)] = hello.Profiles[i].Level;
        }

        return output;
    }

    public static HelloDecodeResult DecodeHello(ReadOnlySpan<byte> data)
    {
        if (data.Length < 4)
        {
            return new HelloDecodeResult(HelloDecodeStatus.NeedMore);
        }

        if (BinaryPrimitives.ReadUInt32BigEndian(data[0..4]) != HelloMagic)
        {
            return new HelloDecodeResult(HelloDecodeStatus.Rejected);
        }

        if (data.Length < 13)
        {
            return new HelloDecodeResult(HelloDecodeStatus.NeedMore);
        }

        var count = data[12];
        var total = 13 + (count * 2);
        if (data.Length < total)
        {
            return new HelloDecodeResult(HelloDecodeStatus.NeedMore);
        }

        var profiles = new List<AvcProfile>(count);
        for (var i = 0; i < count; i++)
        {
            var offset = 13 + (i * 2);
            profiles.Add(new AvcProfile(data[offset], data[offset + 1]));
        }

        var msg = new HelloMessage(
            BinaryPrimitives.ReadUInt16BigEndian(data[4..6]),
            BinaryPrimitives.ReadUInt16BigEndian(data[6..8]),
            BinaryPrimitives.ReadUInt16BigEndian(data[8..10]),
            BinaryPrimitives.ReadUInt16BigEndian(data[10..12]),
            profiles);

        return new HelloDecodeResult(HelloDecodeStatus.Ready, msg, total);
    }

    public static AvcProfile ChooseBestAvcProfile(IReadOnlyList<AvcProfile> profiles)
    {
        ArgumentNullException.ThrowIfNull(profiles);
        var real = profiles.Where(p => p.Profile < 0x80).ToList();
        foreach (var target in new byte[] { 100, 77, 66 })
        {
            var levels = real.Where(p => p.Profile == target).Select(p => p.Level).ToList();
            if (levels.Count > 0)
            {
                return new AvcProfile(target, levels.Max());
            }
        }

        return new AvcProfile(66, 31);
    }

    public static byte[] EncodeAck(HelloAck ack)
    {
        ArgumentNullException.ThrowIfNull(ack);
        var output = new byte[13];
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(0), AckMagic);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(4), ack.Version);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(6), ack.WidthPx);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(8), ack.HeightPx);
        output[10] = ack.Profile;
        output[11] = ack.Level;
        output[12] = ack.Fps;
        return output;
    }

    public static byte[] EncodeError(ushort code)
    {
        var output = new byte[8];
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(0), ErrorMagic);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(4), ProtocolVersion);
        BinaryPrimitives.WriteUInt16BigEndian(output.AsSpan(6), code);
        return output;
    }
}
