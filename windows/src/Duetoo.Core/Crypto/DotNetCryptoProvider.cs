using System.Security.Cryptography;

namespace Duetoo.Core.Crypto;

/// <summary>
/// Built-in .NET 8 crypto provider (zero native third-party DLL dependencies).
/// Uses NIST P-256 ECDH/ECDSA (raw IEEE P1363 64-byte signatures), HKDF-SHA256,
/// and ChaCha20-Poly1305 AEAD.
/// </summary>
public sealed class DotNetCryptoProvider : IPairingCryptoProvider, IAeadCryptoProvider
{
    public byte[] Sha256(ReadOnlySpan<byte> data) =>
        SHA256.HashData(data);

    public byte[] HmacSha256(ReadOnlySpan<byte> key, ReadOnlySpan<byte> message) =>
        HMACSHA256.HashData(key, message);

    public byte[] HkdfSha256(ReadOnlySpan<byte> ikm, ReadOnlySpan<byte> salt, ReadOnlySpan<byte> info, int byteCount)
    {
        var output = new byte[byteCount];
        HKDF.DeriveKey(HashAlgorithmName.SHA256, ikm, output, salt, info);
        return output;
    }

    public byte[] RandomBytes(int count) =>
        RandomNumberGenerator.GetBytes(count);

    public byte[] GeneratePrivateKey()
    {
        using var ecdh = ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
        var parameters = ecdh.ExportParameters(includePrivateParameters: true);
        return parameters.D!;
    }

    public byte[] PublicKeyFromPrivate(ReadOnlySpan<byte> privateKey)
    {
        using var ecdh = ECDiffieHellman.Create(new ECParameters
        {
            Curve = ECCurve.NamedCurves.nistP256,
            D = privateKey.ToArray(),
        });
        var parameters = ecdh.ExportParameters(includePrivateParameters: false);
        return EncodeUncompressedPoint(parameters.Q);
    }

    public byte[] SharedSecret(ReadOnlySpan<byte> privateKey, ReadOnlySpan<byte> peerPublicKey)
    {
        using var self = ECDiffieHellman.Create(new ECParameters
        {
            Curve = ECCurve.NamedCurves.nistP256,
            D = privateKey.ToArray(),
        });
        using var peer = ECDiffieHellman.Create(new ECParameters
        {
            Curve = ECCurve.NamedCurves.nistP256,
            Q = DecodeUncompressedPoint(peerPublicKey),
        });
        // Raw X-coordinate of ECDH shared point (matches CryptoKit & Java/Android KeyAgreement).
        return self.DeriveRawSecretAgreement(peer.PublicKey);
    }

    public byte[] Sign(ReadOnlySpan<byte> privateKey, ReadOnlySpan<byte> message)
    {
        using var ecdsa = ECDsa.Create(new ECParameters
        {
            Curve = ECCurve.NamedCurves.nistP256,
            D = privateKey.ToArray(),
        });
        return ecdsa.SignData(message, HashAlgorithmName.SHA256, DSASignatureFormat.IeeeP1363FixedFieldConcatenation);
    }

    public bool Verify(ReadOnlySpan<byte> publicKey, ReadOnlySpan<byte> message, ReadOnlySpan<byte> signature)
    {
        try
        {
            using var ecdsa = ECDsa.Create(new ECParameters
            {
                Curve = ECCurve.NamedCurves.nistP256,
                Q = DecodeUncompressedPoint(publicKey),
            });
            return ecdsa.VerifyData(message, signature, HashAlgorithmName.SHA256, DSASignatureFormat.IeeeP1363FixedFieldConcatenation);
        }
        catch (Exception ex) when (ex is CryptographicException or ArgumentException)
        {
            return false;
        }
    }

    public byte[] SealChaChaPoly(
        ReadOnlySpan<byte> key,
        ReadOnlySpan<byte> nonce,
        ReadOnlySpan<byte> plaintext,
        ReadOnlySpan<byte> aad)
    {
        using var aead = new ChaCha20Poly1305(key);
        var output = new byte[plaintext.Length + TransportCrypto.TagSize];
        var ciphertext = output.AsSpan(0, plaintext.Length);
        var tag = output.AsSpan(plaintext.Length, TransportCrypto.TagSize);
        aead.Encrypt(nonce, plaintext, ciphertext, tag, aad);
        return output;
    }

    public byte[] OpenChaChaPoly(
        ReadOnlySpan<byte> key,
        ReadOnlySpan<byte> nonce,
        ReadOnlySpan<byte> ciphertextAndTag,
        ReadOnlySpan<byte> aad)
    {
        if (ciphertextAndTag.Length < TransportCrypto.TagSize)
        {
            throw new CryptographicException("Ciphertext shorter than Poly1305 tag.");
        }

        using var aead = new ChaCha20Poly1305(key);
        var ctLen = ciphertextAndTag.Length - TransportCrypto.TagSize;
        var plaintext = new byte[ctLen];
        var ciphertext = ciphertextAndTag[..ctLen];
        var tag = ciphertextAndTag[ctLen..];
        aead.Decrypt(nonce, ciphertext, tag, plaintext, aad);
        return plaintext;
    }

    private static byte[] EncodeUncompressedPoint(ECPoint q)
    {
        var output = new byte[65];
        output[0] = 0x04;
        q.X!.CopyTo(output, 1);
        q.Y!.CopyTo(output, 33);
        return output;
    }

    private static ECPoint DecodeUncompressedPoint(ReadOnlySpan<byte> point)
    {
        if (point.Length != 65 || point[0] != 0x04)
        {
            throw new ArgumentException("Expected 65-byte uncompressed P-256 SEC1 point.", nameof(point));
        }

        return new ECPoint
        {
            X = point[1..33].ToArray(),
            Y = point[33..65].ToArray(),
        };
    }
}
