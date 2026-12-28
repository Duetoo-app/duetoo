using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;

namespace Duetoo.Core.Crypto;

public enum TransportDirection : byte
{
    HostToDevice = 0,
    DeviceToHost = 1,
}

public enum EncryptedRecordKind
{
    Video,
    Touch,
    Control,
    Ctrl,
}

public sealed class TrafficKeySchedule
{
    public byte[] KeyHostToDevice { get; }
    public byte[] KeyDeviceToHost { get; }
    public byte[] NonceSaltHostToDevice { get; }
    public byte[] NonceSaltDeviceToHost { get; }

    public TrafficKeySchedule(
        byte[] keyHostToDevice,
        byte[] keyDeviceToHost,
        byte[] nonceSaltHostToDevice,
        byte[] nonceSaltDeviceToHost)
    {
        KeyHostToDevice = keyHostToDevice;
        KeyDeviceToHost = keyDeviceToHost;
        NonceSaltHostToDevice = nonceSaltHostToDevice;
        NonceSaltDeviceToHost = nonceSaltDeviceToHost;
    }

    public byte[] KeyFor(TransportDirection direction) =>
        direction == TransportDirection.HostToDevice ? KeyHostToDevice : KeyDeviceToHost;

    public byte[] SaltFor(TransportDirection direction) =>
        direction == TransportDirection.HostToDevice ? NonceSaltHostToDevice : NonceSaltDeviceToHost;

    public void Zeroize()
    {
        CryptographicOperations.ZeroMemory(KeyHostToDevice);
        CryptographicOperations.ZeroMemory(KeyDeviceToHost);
        CryptographicOperations.ZeroMemory(NonceSaltHostToDevice);
        CryptographicOperations.ZeroMemory(NonceSaltDeviceToHost);
    }
}

public static class TransportCrypto
{
    public static readonly byte[] RootInfo = Encoding.UTF8.GetBytes("DUETOO-v3/root");
    public static readonly byte[] ReconnectInfo = Encoding.UTF8.GetBytes("DUETOO-v3/reconnect-session");
    public static readonly byte[] KeyHostToDeviceInfo = Encoding.UTF8.GetBytes("DUETOO-v3/key-host-to-device");
    public static readonly byte[] KeyDeviceToHostInfo = Encoding.UTF8.GetBytes("DUETOO-v3/key-device-to-host");
    public static readonly byte[] NonceSaltInfo = Encoding.UTF8.GetBytes("DUETOO-v3/nonce-salt");
    public static readonly byte[] ConfirmHostToDeviceInfo = Encoding.UTF8.GetBytes("DUETOO-v3/confirm-host-to-device");
    public static readonly byte[] ConfirmDeviceToHostInfo = Encoding.UTF8.GetBytes("DUETOO-v3/confirm-device-to-host");
    public static readonly byte[] ConfirmAadPrefix = Encoding.UTF8.GetBytes("CRYPTO_ON");

    public static readonly byte[] AadVidf = Encoding.UTF8.GetBytes("VIDF");
    public static readonly byte[] AadEtch = Encoding.UTF8.GetBytes("ETCH");
    public static readonly byte[] AadDaut = Encoding.UTF8.GetBytes("DAUT");
    public static readonly byte[] AadCtrl = Encoding.UTF8.GetBytes("CTRL");

    public const int NonceSize = 12;
    public const int TagSize = 16;
    public const int Overhead = NonceSize + TagSize;
    public static readonly byte[] ConfirmNonce = new byte[NonceSize];

    public static byte[] RootFromSessionKey(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> sessionKey,
        ReadOnlySpan<byte> transcript)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        return crypto.HkdfSha256(
            sessionKey,
            ReadOnlySpan<byte>.Empty,
            PairingCrypto.Concat(RootInfo, transcript),
            32);
    }

    public static byte[] RootFromReconnectEcdh(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> sharedZ,
        ReadOnlySpan<byte> nonceC,
        ReadOnlySpan<byte> nonceH,
        ReadOnlySpan<byte> deviceId,
        ReadOnlySpan<byte> hostId)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        return crypto.HkdfSha256(
            sharedZ,
            PairingCrypto.Concat(nonceC, nonceH),
            PairingCrypto.Concat(ReconnectInfo, deviceId, hostId),
            32);
    }

    public static TrafficKeySchedule DeriveSchedule(IPairingCryptoProvider crypto, ReadOnlySpan<byte> kRoot)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        var h2d = crypto.HkdfSha256(kRoot, ReadOnlySpan<byte>.Empty, KeyHostToDeviceInfo, 32);
        var d2h = crypto.HkdfSha256(kRoot, ReadOnlySpan<byte>.Empty, KeyDeviceToHostInfo, 32);
        var salts = crypto.HkdfSha256(kRoot, ReadOnlySpan<byte>.Empty, NonceSaltInfo, 8);
        return new TrafficKeySchedule(h2d, d2h, salts[..4], salts[4..8]);
    }

    public static (byte[] HostToDevice, byte[] DeviceToHost) DeriveConfirmKeys(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> kRoot)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        var h2d = crypto.HkdfSha256(kRoot, ReadOnlySpan<byte>.Empty, ConfirmHostToDeviceInfo, 32);
        var d2h = crypto.HkdfSha256(kRoot, ReadOnlySpan<byte>.Empty, ConfirmDeviceToHostInfo, 32);
        return (h2d, d2h);
    }

    public static byte[] ConfirmAad(TransportDirection direction) =>
        PairingCrypto.Concat(ConfirmAadPrefix, new[] { (byte)direction });

    public static byte[] SealConfirm(
        IAeadCryptoProvider aead,
        ReadOnlySpan<byte> key,
        TransportDirection direction,
        ReadOnlySpan<byte> plaintext)
    {
        ArgumentNullException.ThrowIfNull(aead);
        var sealedBytes = aead.SealChaChaPoly(key, ConfirmNonce, plaintext, ConfirmAad(direction));
        return PairingCrypto.Concat(ConfirmNonce, sealedBytes);
    }

    public static byte[] Nonce(ReadOnlySpan<byte> saltPrefix, ulong counter)
    {
        if (saltPrefix.Length != 4)
        {
            throw new ArgumentException("Nonce salt prefix must be 4 bytes.", nameof(saltPrefix));
        }

        var nonce = new byte[NonceSize];
        saltPrefix.CopyTo(nonce);
        BinaryPrimitives.WriteUInt64BigEndian(nonce.AsSpan(4), counter);
        return nonce;
    }

    public static byte[] BuildAad(
        EncryptedRecordKind kind,
        TransportDirection direction,
        byte? dautType = null) =>
        kind switch
        {
            EncryptedRecordKind.Video => PairingCrypto.Concat(AadVidf, new[] { (byte)direction }),
            EncryptedRecordKind.Touch => PairingCrypto.Concat(AadEtch, new[] { (byte)direction }),
            EncryptedRecordKind.Ctrl => PairingCrypto.Concat(AadCtrl, new[] { (byte)direction }),
            EncryptedRecordKind.Control => PairingCrypto.Concat(AadDaut, new[] { dautType ?? 0, (byte)direction }),
            _ => throw new ArgumentOutOfRangeException(nameof(kind)),
        };
}
