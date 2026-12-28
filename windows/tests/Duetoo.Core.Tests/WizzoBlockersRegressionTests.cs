using Duetoo.Core.Crypto;
using Duetoo.Core.Pairing;
using Duetoo.Core.Video;
using Duetoo.Core.Wire;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class WizzoBlockersRegressionTests
{
    private readonly DotNetCryptoProvider _crypto = new();

    [Fact]
    public async Task B1_BufferedFrameReader_PreservesCoalescedIdentAfterHello()
    {
        var hello = HandshakeWire.EncodeHello(new HelloMessage(3, 1920, 1080, 320, [new AvcProfile(100, 41)]));
        var identPayload = PairingCrypto.Concat(
            new byte[16],
            _crypto.PublicKeyFromPrivate(_crypto.GeneratePrivateKey()),
            new byte[32],
            new byte[32],
            new byte[] { 4 },
            System.Text.Encoding.UTF8.GetBytes("Test"));
        var identFrame = AuthFrameWire.Encode(new DautFrame(DautFrameType.Ident, identPayload));

        // Coalesce HELLO + IDENT in the exact same stream write.
        var combined = PairingCrypto.Concat(hello, identFrame);
        using var ms = new MemoryStream(combined);
        var reader = new BufferedFrameReader(ms);

        var parsedHello = await reader.ReadHelloAsync(CancellationToken.None);
        Assert.NotNull(parsedHello);
        Assert.Equal(3, parsedHello.Version);

        var parsedIdent = await reader.ReadDautFrameAsync(CancellationToken.None);
        Assert.NotNull(parsedIdent);
        Assert.Equal(DautFrameType.Ident, parsedIdent.Type);
        Assert.Equal("Test", AuthFrameWire.DecodeIdent(parsedIdent.Payload)!.Name);
    }

    [Fact]
    public void B2_DisplayModeFrame_EncodeSealed_DecryptsOnDevice()
    {
        var kRoot = _crypto.RandomBytes(32);
        var host = new SessionCryptoState(_crypto, _crypto, kRoot, roleIsHost: true);
        var device = new SessionCryptoState(_crypto, _crypto, kRoot, roleIsHost: false);

        var wire = DisplayModeFrame.EncodeSealed(host, DisplayMode.Mirror);
        var decoded = AuthFrameWire.Decode(wire);
        Assert.Equal(DautDecodeStatus.Ready, decoded.Status);
        Assert.Equal(DautFrameType.DisplayMode, decoded.Frame!.Type);

        var sealedParts = EncryptedRecordWire.TryDecodeSealedDautPayload(decoded.Frame.Payload);
        Assert.NotNull(sealedParts);
        var plain = device.Open(
            EncryptedRecordKind.Control,
            sealedParts.Value.Nonce,
            sealedParts.Value.CiphertextAndTag,
            dautType: DisplayModeFrame.TypeDisplayMode);
        Assert.Equal(new byte[] { (byte)DisplayMode.Mirror }, plain);
    }

    [Fact]
    public void B3_ReconnectSignatures_VerifyRoundTrip()
    {
        var hostPriv = _crypto.GeneratePrivateKey();
        var hostPub = _crypto.PublicKeyFromPrivate(hostPriv);
        var devPriv = _crypto.GeneratePrivateKey();
        var devPub = _crypto.PublicKeyFromPrivate(devPriv);
        var ephHPriv = _crypto.GeneratePrivateKey();
        var ephHPub = _crypto.PublicKeyFromPrivate(ephHPriv);
        var ephCPriv = _crypto.GeneratePrivateKey();
        var ephCPub = _crypto.PublicKeyFromPrivate(ephCPriv);

        var nonceC = _crypto.RandomBytes(32);
        var nonceH = _crypto.RandomBytes(32);
        var devId = _crypto.RandomBytes(16);
        var hostId = _crypto.RandomBytes(16);

        var hostReauthMsg = PairingCrypto.HostReauthMessage(nonceC, nonceH, devId, hostId);
        Assert.True(_crypto.Verify(hostPub, hostReauthMsg, _crypto.Sign(hostPriv, hostReauthMsg)));

        var devReauthMsg = PairingCrypto.DeviceReauthMessage(nonceC, nonceH, devId, hostId);
        Assert.True(_crypto.Verify(devPub, devReauthMsg, _crypto.Sign(devPriv, devReauthMsg)));

        var offerMsg = PairingCrypto.KeyOfferMessage(nonceC, nonceH, devId, hostId, ephHPub);
        Assert.True(_crypto.Verify(hostPub, offerMsg, _crypto.Sign(hostPriv, offerMsg)));

        var confirmMsg = PairingCrypto.KeyConfirmMessage(nonceC, nonceH, devId, hostId, ephHPub, ephCPub);
        Assert.True(_crypto.Verify(devPub, confirmMsg, _crypto.Sign(devPriv, confirmMsg)));

        var zHost = _crypto.SharedSecret(ephHPriv, ephCPub);
        var zDev = _crypto.SharedSecret(ephCPriv, ephHPub);
        Assert.Equal(zHost, zDev);
        Assert.False(_crypto.Verify(new byte[] { 0, 1, 2 }, offerMsg, new byte[64]));
    }

    [Fact]
    public void L7_EncodeOffer_TruncatesUtf8AtRuneBoundary()
    {
        var offer = AuthFrameWire.EncodeOffer(
            new byte[16],
            new byte[65],
            new byte[32],
            new byte[65],
            "جهاز-مصطفى-الخاص-بالاختبار-الطويل-جدًا");
        var nameLen = offer[16 + 65 + 32 + 65 + 1];
        Assert.InRange(nameLen, 1, 32);
        var nameBytes = offer.AsSpan(16 + 65 + 32 + 65 + 2, nameLen).ToArray();
        var decoded = System.Text.Encoding.UTF8.GetString(nameBytes);
        Assert.DoesNotContain('\uFFFD', decoded);
    }
}
