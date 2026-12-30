using Duetoo.Core.Crypto;
using Duetoo.Core.Testing;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class TransportCryptoFixtureTests
{
    private readonly DotNetCryptoProvider _crypto = new();

    [Fact]
    public void TransportV3_MatchesAllKeyScheduleAndAeadVectors()
    {
        using var doc = FixtureLocator.LoadFixtureJson("transport-v3.json");
        var root = doc.RootElement;
        var ids = root.GetProperty("ids");
        var keys = root.GetProperty("keys");
        var derived = root.GetProperty("derived");
        var plaintexts = root.GetProperty("plaintexts");
        var aead = root.GetProperty("aead");

        var sessionKey = Convert.FromHexString(ids.GetProperty("sessionKeyK").GetString()!);
        var transcript = Convert.FromHexString(ids.GetProperty("transcript").GetString()!);
        var deviceId = Convert.FromHexString(ids.GetProperty("deviceId").GetString()!);
        var hostId = Convert.FromHexString(ids.GetProperty("hostId").GetString()!);
        var nonceC = Convert.FromHexString(ids.GetProperty("nonceC").GetString()!);
        var nonceH = Convert.FromHexString(ids.GetProperty("nonceH").GetString()!);
        var ecdhZ = Convert.FromHexString(keys.GetProperty("ecdhZ").GetString()!);

        var kRootFirstPair = TransportCrypto.RootFromSessionKey(_crypto, sessionKey, transcript);
        Assert.Equal(derived.GetProperty("kRootFirstPair").GetString(), Convert.ToHexString(kRootFirstPair).ToLowerInvariant());

        var kRootReconnect = TransportCrypto.RootFromReconnectEcdh(_crypto, ecdhZ, nonceC, nonceH, deviceId, hostId);
        Assert.Equal(derived.GetProperty("kRootReconnect").GetString(), Convert.ToHexString(kRootReconnect).ToLowerInvariant());

        var sched = TransportCrypto.DeriveSchedule(_crypto, kRootFirstPair);
        Assert.Equal(derived.GetProperty("keyHostToDevice").GetString(), Convert.ToHexString(sched.KeyHostToDevice).ToLowerInvariant());
        Assert.Equal(derived.GetProperty("keyDeviceToHost").GetString(), Convert.ToHexString(sched.KeyDeviceToHost).ToLowerInvariant());
        Assert.Equal(derived.GetProperty("nonceSaltHostToDevice").GetString(), Convert.ToHexString(sched.NonceSaltHostToDevice).ToLowerInvariant());
        Assert.Equal(derived.GetProperty("nonceSaltDeviceToHost").GetString(), Convert.ToHexString(sched.NonceSaltDeviceToHost).ToLowerInvariant());

        var reconnectSched = TransportCrypto.DeriveSchedule(_crypto, kRootReconnect);
        Assert.Equal(derived.GetProperty("reconnectKeyHostToDevice").GetString(), Convert.ToHexString(reconnectSched.KeyHostToDevice).ToLowerInvariant());
        Assert.Equal(derived.GetProperty("reconnectKeyDeviceToHost").GetString(), Convert.ToHexString(reconnectSched.KeyDeviceToHost).ToLowerInvariant());
        Assert.Equal(derived.GetProperty("reconnectNonceSaltHostToDevice").GetString(), Convert.ToHexString(reconnectSched.NonceSaltHostToDevice).ToLowerInvariant());
        Assert.Equal(derived.GetProperty("reconnectNonceSaltDeviceToHost").GetString(), Convert.ToHexString(reconnectSched.NonceSaltDeviceToHost).ToLowerInvariant());

        var (confirmH2D, confirmD2H) = TransportCrypto.DeriveConfirmKeys(_crypto, kRootFirstPair);
        Assert.Equal(derived.GetProperty("confirmHostToDevice").GetString(), Convert.ToHexString(confirmH2D).ToLowerInvariant());
        Assert.Equal(derived.GetProperty("confirmDeviceToHost").GetString(), Convert.ToHexString(confirmD2H).ToLowerInvariant());

        // VIDF AEAD vector
        var vidfNonce = TransportCrypto.Nonce(sched.NonceSaltHostToDevice, 0);
        Assert.Equal(aead.GetProperty("vidfNonce0").GetString(), Convert.ToHexString(vidfNonce).ToLowerInvariant());
        var vidfPt = Convert.FromHexString(plaintexts.GetProperty("vidfAnnexB").GetString()!);
        var vidfCt = _crypto.SealChaChaPoly(
            sched.KeyHostToDevice,
            vidfNonce,
            vidfPt,
            TransportCrypto.BuildAad(EncryptedRecordKind.Video, TransportDirection.HostToDevice));
        Assert.Equal(aead.GetProperty("vidfCiphertextAndTag").GetString(), Convert.ToHexString(vidfCt).ToLowerInvariant());
        var vidfOpened = _crypto.OpenChaChaPoly(
            sched.KeyHostToDevice,
            vidfNonce,
            vidfCt,
            TransportCrypto.BuildAad(EncryptedRecordKind.Video, TransportDirection.HostToDevice));
        Assert.Equal(vidfPt, vidfOpened);

        // ETCH AEAD vector
        var touchNonce = TransportCrypto.Nonce(sched.NonceSaltDeviceToHost, 0);
        Assert.Equal(aead.GetProperty("touchNonce0").GetString(), Convert.ToHexString(touchNonce).ToLowerInvariant());
        var touchPt = Convert.FromHexString(plaintexts.GetProperty("touch13").GetString()!);
        var touchCt = _crypto.SealChaChaPoly(
            sched.KeyDeviceToHost,
            touchNonce,
            touchPt,
            TransportCrypto.BuildAad(EncryptedRecordKind.Touch, TransportDirection.DeviceToHost));
        Assert.Equal(aead.GetProperty("touchCiphertextAndTag").GetString(), Convert.ToHexString(touchCt).ToLowerInvariant());

        // CRYPTO_ON confirm vector (plaintext = [suiteId=1, roleHost=1 / roleDevice=2])
        var confirmBlobHost = TransportCrypto.SealConfirm(_crypto, confirmH2D, TransportDirection.HostToDevice, new byte[] { 1, 1 });
        Assert.Equal(aead.GetProperty("cryptoOnHostPayload").GetString(), Convert.ToHexString(confirmBlobHost).ToLowerInvariant());
        var confirmBlobDev = TransportCrypto.SealConfirm(_crypto, confirmD2H, TransportDirection.DeviceToHost, new byte[] { 1, 2 });
        Assert.Equal(aead.GetProperty("cryptoOnDevicePayload").GetString(), Convert.ToHexString(confirmBlobDev).ToLowerInvariant());

        // ECDH P-256 shared secret vector
        var ephCPriv = Convert.FromHexString(keys.GetProperty("ephCPriv").GetString()!);
        var ephHPriv = Convert.FromHexString(keys.GetProperty("ephHPriv").GetString()!);
        var ephCPub = _crypto.PublicKeyFromPrivate(ephCPriv);
        var ephHPub = _crypto.PublicKeyFromPrivate(ephHPriv);
        Assert.Equal(keys.GetProperty("ephCPub").GetString(), Convert.ToHexString(ephCPub).ToLowerInvariant());
        Assert.Equal(keys.GetProperty("ephHPub").GetString(), Convert.ToHexString(ephHPub).ToLowerInvariant());
        Assert.Equal(keys.GetProperty("ecdhZ").GetString(), Convert.ToHexString(_crypto.SharedSecret(ephCPriv, ephHPub)).ToLowerInvariant());
    }
}
