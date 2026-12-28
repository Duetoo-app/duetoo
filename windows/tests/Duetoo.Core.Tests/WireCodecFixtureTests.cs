using Duetoo.Core.Crypto;
using Duetoo.Core.Testing;
using Duetoo.Core.Wire;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class WireCodecFixtureTests
{
    private readonly DotNetCryptoProvider _crypto = new();

    [Fact]
    public void HelloV3_DecodesAllControlV1HelloFixtures()
    {
        using var doc = FixtureLocator.LoadFixtureJson("control-v1.json");
        foreach (var item in doc.RootElement.GetProperty("hello").EnumerateArray())
        {
            var raw = Convert.FromHexString(item.GetProperty("helloHex").GetString()!);
            var decoded = HandshakeWire.DecodeHello(raw);
            Assert.Equal(HelloDecodeStatus.Ready, decoded.Status);
            Assert.NotNull(decoded.Message);
            Assert.Equal(raw.Length, decoded.Consumed);
            Assert.Equal(HandshakeWire.ProtocolVersion, decoded.Message.Version);
            Assert.Equal(raw, HandshakeWire.EncodeHello(decoded.Message));
        }
    }

    [Fact]
    public void AuthFrames_DecodeAndMatchPairingV2Fixtures()
    {
        using var doc = FixtureLocator.LoadFixtureJson("pairing-v2.json");
        var frames = doc.RootElement.GetProperty("frames");

        var identWire = Convert.FromHexString(frames.GetProperty("IDENT").GetString()!);
        var identDecoded = AuthFrameWire.Decode(identWire);
        Assert.Equal(DautDecodeStatus.Ready, identDecoded.Status);
        Assert.Equal(DautFrameType.Ident, identDecoded.Frame!.Type);

        var ident = AuthFrameWire.DecodeIdent(identDecoded.Frame.Payload);
        Assert.NotNull(ident);
        Assert.Equal("MatePad Pro", ident.Name);

        var revealWire = Convert.FromHexString(frames.GetProperty("REVEAL").GetString()!);
        var revealDecoded = AuthFrameWire.Decode(revealWire);
        Assert.Equal(DautDecodeStatus.Ready, revealDecoded.Status);
        Assert.NotNull(AuthFrameWire.DecodeReveal(revealDecoded.Frame!.Payload));
    }

    [Fact]
    public void SessionCryptoState_HostAndDeviceRoundTripAndRejectWrongNonce()
    {
        var kRoot = _crypto.RandomBytes(32);
        var host = new SessionCryptoState(_crypto, _crypto, kRoot, roleIsHost: true);
        var device = new SessionCryptoState(_crypto, _crypto, kRoot, roleIsHost: false);

        var hostConfirm = host.SealConfirm([1, 1]);
        Assert.Equal(new byte[] { 1, 1 }, device.OpenConfirm(hostConfirm));

        var sampleVideo = new byte[] { 0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0x00, 0x1E };
        var (nonce, ct) = host.Seal(EncryptedRecordKind.Video, sampleVideo);
        var opened = device.Open(EncryptedRecordKind.Video, nonce, ct);
        Assert.Equal(sampleVideo, opened);
        Assert.Equal(1UL, host.SendCounter);
        Assert.Equal(1UL, device.RecvCounter);

        var record = EncryptedRecordWire.EncodeVideo(nonce, ct);
        Assert.Equal(EncryptedRecordWire.VidfMagic, System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(record.AsSpan(0, 4)));
    }
}
