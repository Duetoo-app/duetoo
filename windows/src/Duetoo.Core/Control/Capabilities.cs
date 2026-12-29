using System.Buffers.Binary;
using Duetoo.Core.Protocol;

namespace Duetoo.Core.Control;

[Flags]
public enum CapabilityRoles : byte
{
    None = 0,
    Send = 1,
    Receive = 2,
    SendAndReceive = 3,
}

public sealed record CapabilityEntry(
    ushort Id,
    byte MaxRevision,
    CapabilityRoles Roles,
    byte[] Params)
{
    public const int MaxParams = 16;
}

public sealed record ControlCoreParams(
    uint ConnectionWindow,
    uint StreamWindow,
    byte MaxOpenStreams)
{
    public const int EncodedSize = 9;

    public static ControlCoreParams Defaults { get; } = new(262_144, 131_072, 8);

    public byte[] Encode()
    {
        var output = new byte[EncodedSize];
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(0), ConnectionWindow);
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(4), StreamWindow);
        output[8] = MaxOpenStreams;
        return output;
    }

    public static ControlCoreParams? Decode(ReadOnlySpan<byte> data)
    {
        if (data.Length != EncodedSize)
        {
            return null;
        }

        return new ControlCoreParams(
            BinaryPrimitives.ReadUInt32BigEndian(data[0..4]),
            BinaryPrimitives.ReadUInt32BigEndian(data[4..8]),
            data[8]);
    }
}

public sealed record CapsMessage(IReadOnlyList<CapabilityEntry> Entries)
{
    public const int MaxEntries = 32;
    public const int MaxEncodedSize = 1024;

    public byte[]? Encode()
    {
        if (Entries.Count < 1 || Entries.Count > MaxEntries)
        {
            return null;
        }

        using var ms = new MemoryStream();
        ms.WriteByte((byte)Entries.Count);
        Span<byte> idBuf = stackalloc byte[2];
        foreach (var entry in Entries)
        {
            if (entry.MaxRevision == 0 || entry.Roles == CapabilityRoles.None || entry.Params.Length > CapabilityEntry.MaxParams)
            {
                return null;
            }

            BinaryPrimitives.WriteUInt16BigEndian(idBuf, entry.Id);
            ms.Write(idBuf);
            ms.WriteByte(entry.MaxRevision);
            ms.WriteByte((byte)entry.Roles);
            ms.WriteByte((byte)entry.Params.Length);
            ms.Write(entry.Params);
        }

        return ms.Length <= MaxEncodedSize ? ms.ToArray() : null;
    }

    public static CapsMessage? Decode(ReadOnlySpan<byte> data)
    {
        if (data.Length < 1 || data.Length > MaxEncodedSize)
        {
            return null;
        }

        var count = data[0];
        if (count < 1 || count > MaxEntries)
        {
            return null;
        }

        var offset = 1;
        var entries = new List<CapabilityEntry>(count);
        var seen = new HashSet<ushort>();
        for (var i = 0; i < count; i++)
        {
            if (data.Length - offset < 5)
            {
                return null;
            }

            var id = BinaryPrimitives.ReadUInt16BigEndian(data[offset..(offset + 2)]);
            var maxRev = data[offset + 2];
            var roles = (CapabilityRoles)(data[offset + 3] & 0x03);
            var paramLen = data[offset + 4];
            offset += 5;

            if (maxRev == 0 || roles == CapabilityRoles.None || paramLen > CapabilityEntry.MaxParams || data.Length - offset < paramLen || !seen.Add(id))
            {
                return null;
            }

            var paramBytes = data[offset..(offset + paramLen)].ToArray();
            offset += paramLen;
            entries.Add(new CapabilityEntry(id, maxRev, roles, paramBytes));
        }

        return offset == data.Length ? new CapsMessage(entries) : null;
    }
}

public sealed record NegotiatedCapability(
    ushort Id,
    byte Revision,
    bool CanSend,
    bool CanReceive,
    byte[] PeerParams);

public enum NegotiationFailure
{
    None,
    CoreMissing,
    CoreParams,
}

public sealed record NegotiationResult(
    NegotiationFailure Failure,
    IReadOnlyDictionary<ushort, NegotiatedCapability> Capabilities,
    ControlCoreParams? PeerCore = null);

public static class CapabilityNegotiator
{
    public static NegotiationResult Negotiate(CapsMessage local, CapsMessage peer)
    {
        ArgumentNullException.ThrowIfNull(local);
        ArgumentNullException.ThrowIfNull(peer);

        var peerCoreEntry = peer.Entries.FirstOrDefault(e => e.Id == ProtocolConstants.CapCore);
        if (peerCoreEntry is null)
        {
            return new NegotiationResult(NegotiationFailure.CoreMissing, new Dictionary<ushort, NegotiatedCapability>());
        }

        var peerCore = ControlCoreParams.Decode(peerCoreEntry.Params);
        if (peerCore is null)
        {
            return new NegotiationResult(NegotiationFailure.CoreParams, new Dictionary<ushort, NegotiatedCapability>());
        }

        var peerById = peer.Entries.ToDictionary(e => e.Id);
        var negotiated = new Dictionary<ushort, NegotiatedCapability>();
        foreach (var entry in local.Entries)
        {
            if (entry.Id == ProtocolConstants.CapCore || !peerById.TryGetValue(entry.Id, out var other))
            {
                continue;
            }

            negotiated[entry.Id] = new NegotiatedCapability(
                entry.Id,
                Math.Min(entry.MaxRevision, other.MaxRevision),
                entry.Roles.HasFlag(CapabilityRoles.Send) && other.Roles.HasFlag(CapabilityRoles.Receive),
                entry.Roles.HasFlag(CapabilityRoles.Receive) && other.Roles.HasFlag(CapabilityRoles.Send),
                other.Params);
        }

        return new NegotiationResult(NegotiationFailure.None, negotiated, peerCore);
    }
}
