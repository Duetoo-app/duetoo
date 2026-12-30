using Duetoo.Core.Control;
using Duetoo.Core.Input;
using Duetoo.Core.Testing;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class PenAndInputFixtureTests
{
    [Fact]
    public void PenStylusV1_MatchesAllFixtureVectors()
    {
        using var doc = FixtureLocator.LoadFixtureJson("pen-stylus-v1.json");
        foreach (var item in doc.RootElement.GetProperty("messages").EnumerateArray())
        {
            var rawCtrl = Convert.FromHexString(item.GetProperty("hex").GetString()!);
            var decoded = ControlMessage.Decode(rawCtrl);
            Assert.Equal(ControlDecodeStatus.Ok, decoded.Status);

            var msg = decoded.Message!;
            var expected = item.GetProperty("expected");
            if (msg.MessageType == PenEvent.MessageType)
            {
                var pen = PenEvent.Decode(msg.Body);
                Assert.NotNull(pen);
                Assert.Equal(expected.GetProperty("action").GetByte(), (byte)pen.Action);
                Assert.Equal(expected.GetProperty("toolType").GetByte(), (byte)pen.ToolType);
                Assert.Equal(expected.GetProperty("buttons").GetByte(), pen.Buttons);
                Assert.Equal(expected.GetProperty("normX").GetUInt16(), pen.NormX);
                Assert.Equal(expected.GetProperty("normY").GetUInt16(), pen.NormY);
                Assert.Equal(expected.GetProperty("pressure").GetUInt16(), pen.Pressure);
                Assert.Equal(expected.GetProperty("tiltX").GetSByte(), pen.TiltX);
                Assert.Equal(expected.GetProperty("tiltY").GetSByte(), pen.TiltY);
                Assert.Equal(expected.GetProperty("timestampMs").GetUInt32(), pen.TimestampMs);
                Assert.Equal(msg.Body, pen.Encode());
            }
            else if (msg.MessageType == PenConfig.MessageType)
            {
                var cfg = PenConfig.Decode(msg.Body);
                Assert.NotNull(cfg);
                Assert.Equal(expected.GetProperty("enabled").GetBoolean(), cfg.Enabled);
                Assert.Equal(expected.GetProperty("palmRejection").GetBoolean(), cfg.PalmRejection);
                Assert.Equal(msg.Body, cfg.Encode());
            }
        }
    }

    [Fact]
    public void CoordinateMapper_HandlesNegativeOriginsAndPressureScaling()
    {
        var rect = new MonitorRect(-1920, -1080, 0, 0);
        Assert.Equal((-1920, -1080), DisplayCoordinateMapper.MapNormalized16(0, 0, rect));
        Assert.Equal((-1, -1), DisplayCoordinateMapper.MapNormalized16(65535, 65535, rect));
        Assert.Equal(0u, DisplayCoordinateMapper.ScalePressureToWindowsInk(0));
        Assert.Equal(1024u, DisplayCoordinateMapper.ScalePressureToWindowsInk(65535));
    }

    [Fact]
    public void PalmRejectionGate_SuppressesFingerDuringStylusAndGraceWindow()
    {
        var gate = new PalmRejectionGate();
        Assert.False(gate.ShouldSuppressFinger(1000));
        gate.OnPenAction(PenAction.Down, 1000);
        Assert.True(gate.ShouldSuppressFinger(1050));
        gate.OnPenAction(PenAction.Up, 1200);
        Assert.True(gate.ShouldSuppressFinger(1300));
        Assert.False(gate.ShouldSuppressFinger(1500));

        // uint32 wraparound check
        gate.OnPenAction(PenAction.Up, uint.MaxValue - 50);
        Assert.True(gate.ShouldSuppressFinger(50));
        Assert.False(gate.ShouldSuppressFinger(300));
    }
}
