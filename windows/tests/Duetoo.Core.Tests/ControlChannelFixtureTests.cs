using Duetoo.Core.Control;
using Duetoo.Core.Testing;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class ControlChannelFixtureTests
{
    [Fact]
    public void ControlV1_MessagesDecodeAndRoundTrip()
    {
        using var doc = FixtureLocator.LoadFixtureJson("control-v1.json");
        var root = doc.RootElement;

        foreach (var item in root.GetProperty("messages").EnumerateArray())
        {
            var raw = Convert.FromHexString(item.GetProperty("hex").GetString()!);
            var decoded = ControlMessage.Decode(raw);
            Assert.Equal(ControlDecodeStatus.Ok, decoded.Status);
            Assert.NotNull(decoded.Message);
            Assert.Equal((ControlFlags)item.GetProperty("flags").GetByte(), decoded.Message.Flags);
            Assert.Equal(item.GetProperty("capabilityId").GetUInt16(), decoded.Message.CapabilityId);
            Assert.Equal(item.GetProperty("messageType").GetUInt16(), decoded.Message.MessageType);
            Assert.Equal(item.GetProperty("streamId").GetUInt32(), decoded.Message.StreamId);
            Assert.Equal(item.GetProperty("bodyHex").GetString(), Convert.ToHexString(decoded.Message.Body).ToLowerInvariant());
        }

        var unsupported = Convert.FromHexString(root.GetProperty("messageUnsupportedRevision").GetString()!);
        Assert.Equal(ControlDecodeStatus.UnsupportedRevision, ControlMessage.Decode(unsupported).Status);

        foreach (var bad in root.GetProperty("messageMalformed").EnumerateArray())
        {
            Assert.Equal(ControlDecodeStatus.Malformed, ControlMessage.Decode(Convert.FromHexString(bad.GetString()!)).Status);
        }
    }

    [Fact]
    public void ControlV1_CapsDecodeAndNegotiationMatchFixture()
    {
        using var doc = FixtureLocator.LoadFixtureJson("control-v1.json");
        var root = doc.RootElement;

        foreach (var item in root.GetProperty("capsValid").EnumerateArray())
        {
            var raw = Convert.FromHexString(item.GetProperty("hex").GetString()!);
            var caps = CapsMessage.Decode(raw);
            Assert.NotNull(caps);
            Assert.Equal(raw, caps.Encode());
        }

        foreach (var item in root.GetProperty("capsMalformed").EnumerateArray())
        {
            var raw = Convert.FromHexString(item.GetProperty("hex").GetString()!);
            Assert.Null(CapsMessage.Decode(raw));
        }

        foreach (var item in root.GetProperty("negotiation").EnumerateArray())
        {
            var local = CapsMessage.Decode(Convert.FromHexString(item.GetProperty("localHex").GetString()!))!;
            var peer = CapsMessage.Decode(Convert.FromHexString(item.GetProperty("peerHex").GetString()!))!;
            var result = CapabilityNegotiator.Negotiate(local, peer);
            var expectedFailure = item.GetProperty("failure").GetString();
            if (expectedFailure is null)
            {
                Assert.Equal(NegotiationFailure.None, result.Failure);
                var expectedCaps = item.GetProperty("negotiated");
                Assert.Equal(expectedCaps.GetArrayLength(), result.Capabilities.Count);
                foreach (var ec in expectedCaps.EnumerateArray())
                {
                    var id = ec.GetProperty("id").GetUInt16();
                    Assert.True(result.Capabilities.TryGetValue(id, out var got));
                    Assert.Equal(ec.GetProperty("revision").GetByte(), got.Revision);
                    Assert.Equal(ec.GetProperty("canSend").GetBoolean(), got.CanSend);
                    Assert.Equal(ec.GetProperty("canReceive").GetBoolean(), got.CanReceive);
                    Assert.Equal(ec.GetProperty("peerParamsHex").GetString(), Convert.ToHexString(got.PeerParams).ToLowerInvariant());
                }
            }
            else if (expectedFailure == "coreMissing")
            {
                Assert.Equal(NegotiationFailure.CoreMissing, result.Failure);
            }
            else if (expectedFailure == "coreParams")
            {
                Assert.Equal(NegotiationFailure.CoreParams, result.Failure);
            }
        }
    }
}
