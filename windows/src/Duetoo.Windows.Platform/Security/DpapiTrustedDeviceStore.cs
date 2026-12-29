using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Duetoo.Core.Pairing;

namespace Duetoo.Windows.Platform.Security;

/// <summary>
/// Persists trusted Android device records encrypted at rest using Windows DPAPI
/// (scoped to the current Windows user).
/// </summary>
[SupportedOSPlatform("windows10.0.19041.0")]
public sealed class DpapiTrustedDeviceStore : ITrustedDeviceStore
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("Duetoo.TrustedDevices.v1");
    private readonly string _filePath;
    private readonly object _gate = new();
    private Dictionary<string, TrustedDeviceRecord> _records;

    public DpapiTrustedDeviceStore(string? filePath = null)
    {
        _filePath = filePath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Duetoo",
            "trusted-devices.dat");
        _records = LoadLocked();
    }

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
            SaveLocked();
        }
    }

    public bool Remove(string deviceIdHex)
    {
        lock (_gate)
        {
            var removed = _records.Remove(deviceIdHex);
            if (removed)
            {
                SaveLocked();
            }

            return removed;
        }
    }

    private Dictionary<string, TrustedDeviceRecord> LoadLocked()
    {
        if (!File.Exists(_filePath))
        {
            return new Dictionary<string, TrustedDeviceRecord>(StringComparer.OrdinalIgnoreCase);
        }

        try
        {
            var protectedBytes = File.ReadAllBytes(_filePath);
            var jsonBytes = ProtectedData.Unprotect(protectedBytes, Entropy, DataProtectionScope.CurrentUser);
            var list = JsonSerializer.Deserialize<List<TrustedDeviceRecord>>(jsonBytes) ?? [];
            return list.ToDictionary(r => r.DeviceIdHex, StringComparer.OrdinalIgnoreCase);
        }
        catch (CryptographicException)
        {
            return new Dictionary<string, TrustedDeviceRecord>(StringComparer.OrdinalIgnoreCase);
        }
        catch (JsonException)
        {
            return new Dictionary<string, TrustedDeviceRecord>(StringComparer.OrdinalIgnoreCase);
        }
    }

    private void SaveLocked()
    {
        var dir = Path.GetDirectoryName(_filePath);
        if (!string.IsNullOrEmpty(dir))
        {
            Directory.CreateDirectory(dir);
        }

        var jsonBytes = JsonSerializer.SerializeToUtf8Bytes(_records.Values.ToList());
        var protectedBytes = ProtectedData.Protect(jsonBytes, Entropy, DataProtectionScope.CurrentUser);
        var tmpPath = _filePath + ".tmp";
        File.WriteAllBytes(tmpPath, protectedBytes);
        File.Move(tmpPath, _filePath, overwrite: true);
    }
}
