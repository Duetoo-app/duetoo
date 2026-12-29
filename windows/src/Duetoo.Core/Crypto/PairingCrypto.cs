using System.Security.Cryptography;
using System.Text;
using Duetoo.Core.Pairing;

namespace Duetoo.Core.Crypto;

public interface IPairingCryptoProvider
{
    byte[] Sha256(ReadOnlySpan<byte> data);
    byte[] HmacSha256(ReadOnlySpan<byte> key, ReadOnlySpan<byte> message);
    byte[] HkdfSha256(ReadOnlySpan<byte> ikm, ReadOnlySpan<byte> salt, ReadOnlySpan<byte> info, int byteCount);
    byte[] RandomBytes(int count);
    byte[] GeneratePrivateKey();
    byte[] PublicKeyFromPrivate(ReadOnlySpan<byte> privateKey);
    byte[] SharedSecret(ReadOnlySpan<byte> privateKey, ReadOnlySpan<byte> peerPublicKey);
    byte[] Sign(ReadOnlySpan<byte> privateKey, ReadOnlySpan<byte> message);
    bool Verify(ReadOnlySpan<byte> publicKey, ReadOnlySpan<byte> message, ReadOnlySpan<byte> signature);
}

public interface IAeadCryptoProvider
{
    byte[] SealChaChaPoly(ReadOnlySpan<byte> key, ReadOnlySpan<byte> nonce, ReadOnlySpan<byte> plaintext, ReadOnlySpan<byte> aad);
    byte[] OpenChaChaPoly(ReadOnlySpan<byte> key, ReadOnlySpan<byte> nonce, ReadOnlySpan<byte> ciphertextAndTag, ReadOnlySpan<byte> aad);
}

public static class PairingCrypto
{
    public static readonly byte[] CommitLabel = Encoding.UTF8.GetBytes("DUETOO-v2/commit");
    public static readonly byte[] TranscriptLabel = Encoding.UTF8.GetBytes("DUETOO-v2/transcript");
    public static readonly byte[] SasLabel = Encoding.UTF8.GetBytes("DUETOO-v2/sas");
    public static readonly byte[] SessionInfo = Encoding.UTF8.GetBytes("DUETOO-v2/session");
    public static readonly byte[] DeviceSigLabel = Encoding.UTF8.GetBytes("DUETOO-v2/device-sig");
    public static readonly byte[] HostSigLabel = Encoding.UTF8.GetBytes("DUETOO-v2/host-sig");
    public static readonly byte[] AcceptLabel = Encoding.UTF8.GetBytes("DUETOO-v2/accept");
    public static readonly byte[] HostReauthLabel = Encoding.UTF8.GetBytes("DUETOO-v2/host-reauth");
    public static readonly byte[] DeviceReauthLabel = Encoding.UTF8.GetBytes("DUETOO-v2/device-reauth");
    public static readonly byte[] QrKeyInfo = Encoding.UTF8.GetBytes("DUETOO-v2/qr-key");
    public static readonly byte[] QrProofLabel = Encoding.UTF8.GetBytes("DUETOO-v2/qr-proof");
    public static readonly byte[] HostFpLabel = Encoding.UTF8.GetBytes("DUETOO-v2/host-fp");
    public static readonly byte[] KeyOfferLabel = Encoding.UTF8.GetBytes("DUETOO-v3/key-offer");
    public static readonly byte[] KeyConfirmLabel = Encoding.UTF8.GetBytes("DUETOO-v3/key-confirm");

    public static byte[] Commitment(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> deviceId,
        ReadOnlySpan<byte> devicePub,
        ReadOnlySpan<byte> nonceC,
        string name,
        ReadOnlySpan<byte> ephC)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        var nameBytes = Encoding.UTF8.GetBytes(name);
        var material = Concat(
            CommitLabel,
            deviceId,
            devicePub,
            nonceC,
            new[] { (byte)nameBytes.Length },
            nameBytes,
            ephC);
        return crypto.Sha256(material);
    }

    public static byte[] Transcript(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> identPayload,
        ReadOnlySpan<byte> offerPayload,
        ReadOnlySpan<byte> ephC)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        return crypto.Sha256(Concat(TranscriptLabel, identPayload, offerPayload, ephC));
    }

    public static byte[] SessionKey(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> sharedZ,
        ReadOnlySpan<byte> nonceC,
        ReadOnlySpan<byte> nonceH)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        return crypto.HkdfSha256(sharedZ, Concat(nonceC, nonceH), SessionInfo, 32);
    }

    public static uint SasDigits(IPairingCryptoProvider crypto, ReadOnlySpan<byte> transcript)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        var digest = crypto.Sha256(Concat(SasLabel, transcript));
        var value = ((uint)digest[0] << 24)
            | ((uint)digest[1] << 16)
            | ((uint)digest[2] << 8)
            | digest[3];
        return value % 1_000_000u;
    }

    public static string FormatSas(uint digits)
    {
        var padded = digits.ToString("D6", System.Globalization.CultureInfo.InvariantCulture);
        return $"{padded[..3]} {padded[3..]}";
    }

    public static byte[] AcceptMac(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> sessionKey,
        ReadOnlySpan<byte> transcript,
        DevicePermission permission,
        bool trusted)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        var message = Concat(
            AcceptLabel,
            transcript,
            new[] { (byte)permission, (byte)(trusted ? 1 : 0) });
        return crypto.HmacSha256(sessionKey, message);
    }

    public static byte[] DeviceSigMessage(ReadOnlySpan<byte> transcript) =>
        Concat(DeviceSigLabel, transcript);

    public static byte[] HostSigMessage(ReadOnlySpan<byte> transcript, DevicePermission permission, bool trusted) =>
        Concat(HostSigLabel, transcript, new[] { (byte)permission, (byte)(trusted ? 1 : 0) });

    public static byte[] HostReauthMessage(
        ReadOnlySpan<byte> nonceC,
        ReadOnlySpan<byte> nonceH,
        ReadOnlySpan<byte> deviceId,
        ReadOnlySpan<byte> hostId) =>
        Concat(HostReauthLabel, nonceC, nonceH, deviceId, hostId);

    public static byte[] DeviceReauthMessage(
        ReadOnlySpan<byte> nonceC,
        ReadOnlySpan<byte> nonceH,
        ReadOnlySpan<byte> deviceId,
        ReadOnlySpan<byte> hostId) =>
        Concat(DeviceReauthLabel, nonceC, nonceH, deviceId, hostId);

    public static byte[] KeyOfferMessage(
        ReadOnlySpan<byte> nonceC,
        ReadOnlySpan<byte> nonceH,
        ReadOnlySpan<byte> deviceId,
        ReadOnlySpan<byte> hostId,
        ReadOnlySpan<byte> ephH) =>
        Concat(KeyOfferLabel, nonceC, nonceH, deviceId, hostId, ephH);

    public static byte[] KeyConfirmMessage(
        ReadOnlySpan<byte> nonceC,
        ReadOnlySpan<byte> nonceH,
        ReadOnlySpan<byte> deviceId,
        ReadOnlySpan<byte> hostId,
        ReadOnlySpan<byte> ephH,
        ReadOnlySpan<byte> ephC) =>
        Concat(KeyConfirmLabel, nonceC, nonceH, deviceId, hostId, ephH, ephC);

    public static byte[] QrKey(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> qrToken,
        ReadOnlySpan<byte> nonceC,
        ReadOnlySpan<byte> nonceH)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        return crypto.HkdfSha256(qrToken, Concat(nonceC, nonceH), QrKeyInfo, 32);
    }

    public static byte[] QrProof(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> qrKey,
        ReadOnlySpan<byte> transcript,
        ReadOnlySpan<byte> qid,
        ReadOnlySpan<byte> deviceId)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        return crypto.HmacSha256(qrKey, Concat(QrProofLabel, transcript, qid, deviceId));
    }

    public static byte[] HostFingerprint(
        IPairingCryptoProvider crypto,
        ReadOnlySpan<byte> hostPub)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        var hash = crypto.Sha256(Concat(HostFpLabel, hostPub));
        return hash[..16];
    }

    public static bool ConstantTimeEquals(ReadOnlySpan<byte> left, ReadOnlySpan<byte> right) =>
        CryptographicOperations.FixedTimeEquals(left, right);

    public static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b)
    {
        var output = new byte[a.Length + b.Length];
        a.CopyTo(output);
        b.CopyTo(output.AsSpan(a.Length));
        return output;
    }

    public static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b, ReadOnlySpan<byte> c)
    {
        var output = new byte[a.Length + b.Length + c.Length];
        var offset = 0;
        a.CopyTo(output.AsSpan(offset)); offset += a.Length;
        b.CopyTo(output.AsSpan(offset)); offset += b.Length;
        c.CopyTo(output.AsSpan(offset));
        return output;
    }

    public static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b, ReadOnlySpan<byte> c, ReadOnlySpan<byte> d)
    {
        var output = new byte[a.Length + b.Length + c.Length + d.Length];
        var offset = 0;
        a.CopyTo(output.AsSpan(offset)); offset += a.Length;
        b.CopyTo(output.AsSpan(offset)); offset += b.Length;
        c.CopyTo(output.AsSpan(offset)); offset += c.Length;
        d.CopyTo(output.AsSpan(offset));
        return output;
    }

    public static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b, ReadOnlySpan<byte> c, ReadOnlySpan<byte> d, ReadOnlySpan<byte> e)
    {
        var output = new byte[a.Length + b.Length + c.Length + d.Length + e.Length];
        var offset = 0;
        a.CopyTo(output.AsSpan(offset)); offset += a.Length;
        b.CopyTo(output.AsSpan(offset)); offset += b.Length;
        c.CopyTo(output.AsSpan(offset)); offset += c.Length;
        d.CopyTo(output.AsSpan(offset)); offset += d.Length;
        e.CopyTo(output.AsSpan(offset));
        return output;
    }

    public static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b, ReadOnlySpan<byte> c, ReadOnlySpan<byte> d, ReadOnlySpan<byte> e, ReadOnlySpan<byte> f)
    {
        var output = new byte[a.Length + b.Length + c.Length + d.Length + e.Length + f.Length];
        var offset = 0;
        a.CopyTo(output.AsSpan(offset)); offset += a.Length;
        b.CopyTo(output.AsSpan(offset)); offset += b.Length;
        c.CopyTo(output.AsSpan(offset)); offset += c.Length;
        d.CopyTo(output.AsSpan(offset)); offset += d.Length;
        e.CopyTo(output.AsSpan(offset)); offset += e.Length;
        f.CopyTo(output.AsSpan(offset));
        return output;
    }

    public static byte[] Concat(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b, ReadOnlySpan<byte> c, ReadOnlySpan<byte> d, ReadOnlySpan<byte> e, ReadOnlySpan<byte> f, ReadOnlySpan<byte> g)
    {
        var output = new byte[a.Length + b.Length + c.Length + d.Length + e.Length + f.Length + g.Length];
        var offset = 0;
        a.CopyTo(output.AsSpan(offset)); offset += a.Length;
        b.CopyTo(output.AsSpan(offset)); offset += b.Length;
        c.CopyTo(output.AsSpan(offset)); offset += c.Length;
        d.CopyTo(output.AsSpan(offset)); offset += d.Length;
        e.CopyTo(output.AsSpan(offset)); offset += e.Length;
        f.CopyTo(output.AsSpan(offset)); offset += f.Length;
        g.CopyTo(output.AsSpan(offset));
        return output;
    }
}
