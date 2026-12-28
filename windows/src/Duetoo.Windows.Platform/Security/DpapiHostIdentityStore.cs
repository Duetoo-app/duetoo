using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Duetoo.Core.Crypto;

namespace Duetoo.Windows.Platform.Security;

public sealed record HostIdentityRecord(
    byte[] HostId,
    byte[] PrivateKey,
    byte[] PublicKey);

[SupportedOSPlatform("windows10.0.19041.0")]
public static class DpapiHostIdentityStore
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("Duetoo.HostIdentity.v1");

    public static HostIdentityRecord LoadOrCreate(IPairingCryptoProvider crypto, string? filePath = null)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        var path = filePath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Duetoo",
            "host-identity.dat");

        if (File.Exists(path))
        {
            try
            {
                var protectedBytes = File.ReadAllBytes(path);
                var json = ProtectedData.Unprotect(protectedBytes, Entropy, DataProtectionScope.CurrentUser);
                var loaded = JsonSerializer.Deserialize<HostIdentityRecord>(json);
                if (loaded is { HostId.Length: 16, PrivateKey.Length: 32, PublicKey.Length: 65 })
                {
                    return loaded;
                }
            }
            catch (CryptographicException)
            {
                // Regenerate below if corrupted or user profile changed.
            }
            catch (JsonException)
            {
                // Regenerate below if corrupted.
            }
        }

        var hostId = crypto.RandomBytes(16);
        var priv = crypto.GeneratePrivateKey();
        var pub = crypto.PublicKeyFromPrivate(priv);
        var record = new HostIdentityRecord(hostId, priv, pub);

        var dir = Path.GetDirectoryName(path);
        if (!string.IsNullOrEmpty(dir))
        {
            Directory.CreateDirectory(dir);
        }

        var serialized = JsonSerializer.SerializeToUtf8Bytes(record);
        var encrypted = ProtectedData.Protect(serialized, Entropy, DataProtectionScope.CurrentUser);
        File.WriteAllBytes(path, encrypted);
        return record;
    }
}
