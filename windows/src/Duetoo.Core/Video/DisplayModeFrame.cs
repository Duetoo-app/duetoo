using System.Buffers.Binary;
using Duetoo.Core.Crypto;

namespace Duetoo.Core.Video;

public enum DisplayMode : byte
{
    Mirror = 0,
    Extend = 1,
}

/// <summary>
/// Spec 014 host→client <c>DISPLAY_MODE</c> frame matching <c>protocol/fixtures/display-mode-v1.json</c>.
/// Magic: <c>"DAUT"</c> (0x44 0x41 0x55 0x54), Type: 0x0C, Length: 0x0001, Payload: 1 byte mode.
/// </summary>
public static class DisplayModeFrame
{
    public const byte TypeDisplayMode = 0x0C;
    private static readonly byte[] Magic = [(byte)'D', (byte)'A', (byte)'U', (byte)'T'];

    public static byte[] Encode(DisplayMode mode)
    {
        var frame = new byte[8];
        Magic.CopyTo(frame, 0);
        frame[4] = TypeDisplayMode;
        BinaryPrimitives.WriteUInt16BigEndian(frame.AsSpan(5), 1);
        frame[7] = (byte)mode;
        return frame;
    }

    /// <summary>
    /// Post-<c>CRYPTO_ON</c> sealed <c>DISPLAY_MODE</c> DAUT frame (Wizzo B2).
    /// Encrypts the 1-byte mode with <c>EncryptedRecordKind.Control</c> and <c>dautType = 0x0C</c>.
    /// </summary>
    public static byte[] EncodeSealed(SessionCryptoState sessionCrypto, DisplayMode mode)
    {
        ArgumentNullException.ThrowIfNull(sessionCrypto);
        var (nonce, ct) = sessionCrypto.Seal(EncryptedRecordKind.Control, [(byte)mode], dautType: TypeDisplayMode);
        var payload = PairingCrypto.Concat(nonce, ct);
        var frame = new byte[7 + payload.Length];
        Magic.CopyTo(frame, 0);
        frame[4] = TypeDisplayMode;
        BinaryPrimitives.WriteUInt16BigEndian(frame.AsSpan(5), (ushort)payload.Length);
        payload.CopyTo(frame, 7);
        return frame;
    }

    public static bool TryDecode(ReadOnlySpan<byte> frame, out DisplayMode mode)
    {
        mode = DisplayMode.Mirror;
        if (frame.Length != 8 || !frame[..4].SequenceEqual(Magic) || frame[4] != TypeDisplayMode)
        {
            return false;
        }

        var len = BinaryPrimitives.ReadUInt16BigEndian(frame[5..7]);
        if (len != 1 || frame[7] > (byte)DisplayMode.Extend)
        {
            return false;
        }

        mode = (DisplayMode)frame[7];
        return true;
    }
}
