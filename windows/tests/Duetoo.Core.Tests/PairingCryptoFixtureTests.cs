using Duetoo.Core.Crypto;
using Duetoo.Core.Pairing;
using Duetoo.Core.Testing;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class PairingCryptoFixtureTests
{
    private readonly DotNetCryptoProvider _crypto = new();

    [Fact]
    public void PairingV2_MatchesDeterministicVectors()
    {
        using var doc = FixtureLocator.LoadFixtureJson("pairing-v2.json");
        var root = doc.RootElement;
        var keys = root.GetProperty("keys");
        var ids = root.GetProperty("ids");
        var derived = root.GetProperty("derived");
        var payloads = root.GetProperty("payloads");

        var deviceId = Convert.FromHexString(ids.GetProperty("deviceId").GetString()!);
        var devicePub = Convert.FromHexString(keys.GetProperty("devicePub").GetString()!);
        var nonceC = Convert.FromHexString(ids.GetProperty("nonceC").GetString()!);
        var nonceH = Convert.FromHexString(ids.GetProperty("nonceH").GetString()!);
        var ephCPub = Convert.FromHexString(keys.GetProperty("ephCPub").GetString()!);
        var name = ids.GetProperty("name").GetString()!;

        var commit = PairingCrypto.Commitment(_crypto, deviceId, devicePub, nonceC, name, ephCPub);
        Assert.Equal(derived.GetProperty("commit").GetString(), Convert.ToHexString(commit).ToLowerInvariant());

        var ident = Convert.FromHexString(payloads.GetProperty("IDENT").GetString()!);
        var offer = Convert.FromHexString(payloads.GetProperty("OFFER").GetString()!);
        var transcript = PairingCrypto.Transcript(_crypto, ident, offer, ephCPub);
        Assert.Equal(derived.GetProperty("transcript").GetString(), Convert.ToHexString(transcript).ToLowerInvariant());

        var ecdhZ = Convert.FromHexString(derived.GetProperty("ecdhZ").GetString()!);
        var sessionKey = PairingCrypto.SessionKey(_crypto, ecdhZ, nonceC, nonceH);
        Assert.Equal(derived.GetProperty("sessionKeyK").GetString(), Convert.ToHexString(sessionKey).ToLowerInvariant());

        var sas = PairingCrypto.SasDigits(_crypto, transcript);
        Assert.Equal(derived.GetProperty("sas").GetUInt32(), sas);
        Assert.Equal(derived.GetProperty("sasFormatted").GetString(), PairingCrypto.FormatSas(sas));

        var acceptMac = PairingCrypto.AcceptMac(_crypto, sessionKey, transcript, DevicePermission.ViewOnly, trusted: true);
        Assert.Equal(derived.GetProperty("acceptMac").GetString(), Convert.ToHexString(acceptMac).ToLowerInvariant());
    }

    [Fact]
    public void PairingV2Qr_MatchesDerivationsAndUriParsing()
    {
        using var doc = FixtureLocator.LoadFixtureJson("pairing-v2-qr.json");
        var root = doc.RootElement;
        var keys = root.GetProperty("keys");
        var qr = root.GetProperty("qr");
        var derived = root.GetProperty("derived");
        var uri = root.GetProperty("uri");
        var errors = root.GetProperty("errors");

        var hostPub = Convert.FromHexString(keys.GetProperty("hostPub").GetString()!);
        var deviceId = Convert.FromHexString(keys.GetProperty("deviceId").GetString()!);
        var nonceC = Convert.FromHexString(keys.GetProperty("nonceC").GetString()!);
        var nonceH = Convert.FromHexString(keys.GetProperty("nonceH").GetString()!);
        var transcript = Convert.FromHexString(keys.GetProperty("transcript").GetString()!);
        var qid = Convert.FromHexString(qr.GetProperty("qid").GetString()!);
        var qrToken = Convert.FromHexString(qr.GetProperty("qrToken").GetString()!);

        var qrKey = PairingCrypto.QrKey(_crypto, qrToken, nonceC, nonceH);
        Assert.Equal(derived.GetProperty("qrKey").GetString(), Convert.ToHexString(qrKey).ToLowerInvariant());

        var proof = PairingCrypto.QrProof(_crypto, qrKey, transcript, qid, deviceId);
        Assert.Equal(derived.GetProperty("proof").GetString(), Convert.ToHexString(proof).ToLowerInvariant());

        var fp = PairingCrypto.HostFingerprint(_crypto, hostPub);
        Assert.Equal(derived.GetProperty("fp").GetString(), Convert.ToHexString(fp).ToLowerInvariant());

        var ipv4Uri = uri.GetProperty("ipv4").GetString()!;
        var parsed = QrPairingPayload.Parse(ipv4Uri);
        Assert.NotNull(parsed);
        Assert.Equal("192.168.1.5", parsed.Address);
        Assert.Equal(7100, parsed.Port);
        Assert.Equal(qrToken, parsed.Token);
        Assert.Equal(ipv4Uri, parsed.ToUriString());

        Assert.Null(QrPairingPayload.Parse(errors.GetProperty("wrongVersion").GetString()!));
        Assert.Null(QrPairingPayload.Parse(errors.GetProperty("missingToken").GetString()!));
        Assert.Null(QrPairingPayload.Parse(errors.GetProperty("notPairScheme").GetString()!));
    }
}
