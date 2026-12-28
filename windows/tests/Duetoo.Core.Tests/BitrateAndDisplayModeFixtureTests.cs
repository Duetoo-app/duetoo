using Duetoo.Core.Testing;
using Duetoo.Core.Video;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class BitrateAndDisplayModeFixtureTests
{
    [Fact]
    public void BitratePlan_MatchesAllFixtureCases()
    {
        using var doc = FixtureLocator.LoadFixtureJson("bitrate-plan.json");
        var root = doc.RootElement;

        foreach (var item in root.GetProperty("cases").EnumerateArray())
        {
            var width = item.GetProperty("width").GetInt32();
            var height = item.GetProperty("height").GetInt32();
            var fps = item.GetProperty("fps").GetInt32();
            var preset = Enum.Parse<QualityPreset>(item.GetProperty("preset").GetString()!, ignoreCase: true);
            var link = Enum.Parse<LinkKind>(item.GetProperty("link").GetString()!, ignoreCase: true);
            var codec = Enum.Parse<StreamCodec>(item.GetProperty("codec").GetString()!, ignoreCase: true);
            var expected = item.GetProperty("expected_bps").GetInt32();

            var actual = BitratePlanner.TargetBps(width, height, fps, preset, link, codec);
            Assert.Equal(expected, actual);
        }

        Assert.Equal(root.GetProperty("hevc_profile_idc").GetByte(), QualityPresetExtensions.HevcProfileIdc);
    }

    [Fact]
    public void BitratePlan_HevcScalesBySeventyPercent()
    {
        var avc = BitratePlanner.TargetBps(1920, 1080, 60, QualityPreset.Balanced, LinkKind.Usb, StreamCodec.Avc);
        var hevc = BitratePlanner.TargetBps(1920, 1080, 60, QualityPreset.Balanced, LinkKind.Usb, StreamCodec.Hevc);
        Assert.True(hevc < avc);
        Assert.Equal((int)Math.Round(1920.0 * 1080 * 60 * 0.09 * 0.70), hevc);
    }

    [Fact]
    public void DisplayModeFrame_MatchesFixtureVectors()
    {
        using var doc = FixtureLocator.LoadFixtureJson("display-mode-v1.json");
        var frames = doc.RootElement.GetProperty("frames");

        var mirrorBytes = DisplayModeFrame.Encode(DisplayMode.Mirror);
        Assert.Equal(frames.GetProperty("DISPLAY_MODE_MIRROR").GetString(), Convert.ToHexString(mirrorBytes).ToLowerInvariant());
        Assert.True(DisplayModeFrame.TryDecode(mirrorBytes, out var decodedMirror));
        Assert.Equal(DisplayMode.Mirror, decodedMirror);

        var extendBytes = DisplayModeFrame.Encode(DisplayMode.Extend);
        Assert.Equal(frames.GetProperty("DISPLAY_MODE_EXTEND").GetString(), Convert.ToHexString(extendBytes).ToLowerInvariant());
        Assert.True(DisplayModeFrame.TryDecode(extendBytes, out var decodedExtend));
        Assert.Equal(DisplayMode.Extend, decodedExtend);

        Assert.False(DisplayModeFrame.TryDecode(new byte[] { 0, 1, 2 }, out _));
    }

    [Fact]
    public void VideoTeardownController_SerializesStartStopAndStopAll()
    {
        var controller = new VideoTeardownController();
        var starts = 0;
        var stops = 0;

        Assert.True(controller.TryStart("dev-1", () => starts++));
        Assert.False(controller.TryStart("dev-1", () => starts++));
        Assert.Equal(1, starts);
        Assert.Equal(1, controller.ActiveCount);

        Assert.True(controller.TryStart("dev-2", () => starts++));
        Assert.Equal(2, controller.ActiveCount);

        Assert.True(controller.Stop("dev-1", () => stops++));
        Assert.False(controller.Stop("dev-1", () => stops++));
        Assert.Equal(1, stops);

        var stoppedAll = controller.StopAll(_ => stops++);
        Assert.Equal(1, stoppedAll);
        Assert.Equal(0, controller.ActiveCount);
        Assert.Equal(2, stops);
    }
}
