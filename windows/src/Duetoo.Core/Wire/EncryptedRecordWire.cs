using System.Buffers.Binary;
using Duetoo.Core.Crypto;

namespace Duetoo.Core.Wire;

/// <summary>
/// Wire framing for Spec 015 encrypted <c>VIDF</c>, <c>ETCH</c>, and <c>CTRL</c> records.
/// </summary>
public static class EncryptedRecordWire
{
    public const uint VidfMagic = 0x56494446; // "VIDF"
    public const uint EtchMagic = 0x45544348; // "ETCH"
    public const uint CtrlMagic = 0x4354524C; // "CTRL"

    public static byte[] EncodeVideo(ReadOnlySpan<byte> nonce, ReadOnlySpan<byte> ciphertextAndTag)
    {
        var size = nonce.Length + ciphertextAndTag.Length;
        var output = new byte[8 + size];
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(0), VidfMagic);
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(4), (uint)size);
        nonce.CopyTo(output.AsSpan(8));
        ciphertextAndTag.CopyTo(output.AsSpan(8 + nonce.Length));
        return output;
    }

    public static byte[] EncodeCtrl(ReadOnlySpan<byte> nonce, ReadOnlySpan<byte> ciphertextAndTag)
    {
        var size = nonce.Length + ciphertextAndTag.Length;
        var output = new byte[8 + size];
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(0), CtrlMagic);
        BinaryPrimitives.WriteUInt32BigEndian(output.AsSpan(4), (uint)size);
        nonce.CopyTo(output.AsSpan(8));
        ciphertextAndTag.CopyTo(output.AsSpan(8 + nonce.Length));
        return output;
    }

    public static (byte[] Nonce, byte[] CiphertextAndTag)? TryDecodeSealedDautPayload(ReadOnlySpan<byte> payload)
    {
        if (payload.Length < TransportCrypto.Overhead)
        {
            return null;
        }

        return (
            payload[..TransportCrypto.NonceSize].ToArray(),
            payload[TransportCrypto.NonceSize..].ToArray());
    }
}
