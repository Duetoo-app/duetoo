using System.Security.Cryptography;

namespace Duetoo.Core.Crypto;

/// <summary>
/// Monotonic directional AEAD counter &amp; seal/open state for one encrypted TCP session.
/// </summary>
public sealed class SessionCryptoState
{
    private const ulong MaxCounter = 1UL << 62;
    private readonly IAeadCryptoProvider _aead;
    private readonly TrafficKeySchedule _schedule;
    private readonly byte[] _confirmSendKey;
    private readonly byte[] _confirmRecvKey;
    private readonly TransportDirection _sendDirection;
    private readonly TransportDirection _recvDirection;

    public ulong SendCounter { get; private set; }
    public ulong RecvCounter { get; private set; }

    public SessionCryptoState(
        IPairingCryptoProvider crypto,
        IAeadCryptoProvider aead,
        ReadOnlySpan<byte> kRoot,
        bool roleIsHost)
    {
        ArgumentNullException.ThrowIfNull(crypto);
        ArgumentNullException.ThrowIfNull(aead);
        _aead = aead;
        _schedule = TransportCrypto.DeriveSchedule(crypto, kRoot);
        var (confirmH2D, confirmD2H) = TransportCrypto.DeriveConfirmKeys(crypto, kRoot);
        if (roleIsHost)
        {
            _sendDirection = TransportDirection.HostToDevice;
            _recvDirection = TransportDirection.DeviceToHost;
            _confirmSendKey = confirmH2D;
            _confirmRecvKey = confirmD2H;
        }
        else
        {
            _sendDirection = TransportDirection.DeviceToHost;
            _recvDirection = TransportDirection.HostToDevice;
            _confirmSendKey = confirmD2H;
            _confirmRecvKey = confirmH2D;
        }
    }

    public byte[] SealConfirm(ReadOnlySpan<byte> plaintext) =>
        TransportCrypto.SealConfirm(_aead, _confirmSendKey, _sendDirection, plaintext);

    public byte[] OpenConfirm(ReadOnlySpan<byte> blob)
    {
        if (blob.Length < TransportCrypto.Overhead)
        {
            throw new CryptographicException("Confirm blob too short.");
        }

        var nonce = blob[..TransportCrypto.NonceSize];
        if (!PairingCrypto.ConstantTimeEquals(nonce, TransportCrypto.ConfirmNonce))
        {
            throw new CryptographicException("Invalid confirm nonce.");
        }

        return _aead.OpenChaChaPoly(
            _confirmRecvKey,
            nonce,
            blob[TransportCrypto.NonceSize..],
            TransportCrypto.ConfirmAad(_recvDirection));
    }

    public (byte[] Nonce, byte[] CiphertextAndTag) Seal(
        EncryptedRecordKind kind,
        ReadOnlySpan<byte> plaintext,
        byte? dautType = null)
    {
        if (SendCounter >= MaxCounter)
        {
            throw new CryptographicException("Send nonce counter exhausted.");
        }

        var nonce = TransportCrypto.Nonce(_schedule.SaltFor(_sendDirection), SendCounter);
        var aad = TransportCrypto.BuildAad(kind, _sendDirection, dautType);
        var sealedBytes = _aead.SealChaChaPoly(_schedule.KeyFor(_sendDirection), nonce, plaintext, aad);
        SendCounter++;
        return (nonce, sealedBytes);
    }

    public byte[] Open(
        EncryptedRecordKind kind,
        ReadOnlySpan<byte> nonce,
        ReadOnlySpan<byte> ciphertextAndTag,
        byte? dautType = null)
    {
        if (RecvCounter >= MaxCounter)
        {
            throw new CryptographicException("Receive nonce counter exhausted.");
        }

        var expected = TransportCrypto.Nonce(_schedule.SaltFor(_recvDirection), RecvCounter);
        if (!PairingCrypto.ConstantTimeEquals(nonce, expected))
        {
            throw new CryptographicException("Unexpected receive nonce.");
        }

        var aad = TransportCrypto.BuildAad(kind, _recvDirection, dautType);
        var plain = _aead.OpenChaChaPoly(_schedule.KeyFor(_recvDirection), nonce, ciphertextAndTag, aad);
        RecvCounter++;
        return plain;
    }

    public void Zeroize()
    {
        _schedule.Zeroize();
        CryptographicOperations.ZeroMemory(_confirmSendKey);
        CryptographicOperations.ZeroMemory(_confirmRecvKey);
        SendCounter = MaxCounter;
        RecvCounter = MaxCounter;
    }
}
