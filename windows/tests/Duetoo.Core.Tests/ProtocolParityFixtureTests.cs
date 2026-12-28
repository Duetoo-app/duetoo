using System.Text.Json;
using Duetoo.Core.Protocol;
using Duetoo.Core.Testing;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class ProtocolParityFixtureTests
{
    public static TheoryData<string> RequiredFixtures => new()
    {
        "transport-v3.json",
        "pairing-v2.json",
        "pairing-v2-qr.json",
        "control-v1.json",
        "control-scenarios-v1.json",
        "bitrate-plan.json",
        "display-mode-v1.json",
        "file-transfer-v1.json",
        "clipboard-v1.json",
        "notifications-v1.json",
        "reverse-cast-v1.json",
        "cast-annexb-v1.json",
        "reverse-cast-input-v1.json",
        "shared-km-v1.json",
        "webcam-mic-v1.json",
        "pen-stylus-v1.json",
    };

    [Theory]
    [MemberData(nameof(RequiredFixtures))]
    public void SharedFixture_ExistsAndIsValidJson(string fileName)
    {
        using var doc = FixtureLocator.LoadFixtureJson(fileName);
        Assert.NotEqual(JsonValueKind.Undefined, doc.RootElement.ValueKind);
    }

    [Fact]
    public void ProtocolConstants_MatchParityContract()
    {
        Assert.Equal("DUET", ProtocolConstants.Magic);
        Assert.Equal(3, ProtocolConstants.ProtocolVersion);
        Assert.Equal(7100, ProtocolConstants.DefaultTcpPort);
        Assert.Equal("_duetoo._tcp.local", ProtocolConstants.MdnsServiceType);
        Assert.Equal(0x0001, ProtocolConstants.CapCore);
        Assert.Equal(0x0010, ProtocolConstants.CapFileTransfer);
        Assert.Equal(0x0011, ProtocolConstants.CapClipboard);
        Assert.Equal(0x0020, ProtocolConstants.CapNotifications);
        Assert.Equal(0x0030, ProtocolConstants.CapReverseCast);
        Assert.Equal(0x0031, ProtocolConstants.CapReverseCastInput);
        Assert.Equal(0x0032, ProtocolConstants.CapSharedKm);
        Assert.Equal(0x0033, ProtocolConstants.CapWebcamMic);
        Assert.Equal(0x0034, ProtocolConstants.CapPenStylus);
        Assert.Equal(0x0040, ProtocolConstants.CapDeviceHub);
    }
}
