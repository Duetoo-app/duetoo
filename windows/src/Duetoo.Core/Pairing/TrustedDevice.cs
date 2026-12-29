namespace Duetoo.Core.Pairing;

public enum DevicePermission : byte
{
    ViewOnly = 0,
    Control = 1,
}

public sealed record TrustedDeviceRecord(
    string DeviceIdHex,
    string DisplayName,
    byte[] PublicKey,
    DevicePermission Permission,
    ulong TrustEpoch,
    DateTimeOffset LastSeenUtc);

public interface ITrustedDeviceStore
{
    IReadOnlyList<TrustedDeviceRecord> List();
    TrustedDeviceRecord? Find(string deviceIdHex);
    void Upsert(TrustedDeviceRecord record);
    bool Remove(string deviceIdHex);
}

public sealed class InMemoryTrustedDeviceStore : ITrustedDeviceStore
{
    private readonly object _gate = new();
    private readonly Dictionary<string, TrustedDeviceRecord> _records = new(StringComparer.OrdinalIgnoreCase);

    public IReadOnlyList<TrustedDeviceRecord> List()
    {
        lock (_gate)
        {
            return _records.Values.ToList();
        }
    }

    public TrustedDeviceRecord? Find(string deviceIdHex)
    {
        lock (_gate)
        {
            return _records.TryGetValue(deviceIdHex, out var record) ? record : null;
        }
    }

    public void Upsert(TrustedDeviceRecord record)
    {
        ArgumentNullException.ThrowIfNull(record);
        lock (_gate)
        {
            _records[record.DeviceIdHex] = record;
        }
    }

    public bool Remove(string deviceIdHex)
    {
        lock (_gate)
        {
            return _records.Remove(deviceIdHex);
        }
    }
}
