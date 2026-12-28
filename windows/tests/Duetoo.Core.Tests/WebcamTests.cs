using Duetoo.Core.Features;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class WebcamTests
{
    [Fact]
    public void Controller_SelectsModeAndTogglesLens()
    {
        var win11 = new WebcamSessionController(supportsVirtualCamera: true);
        Assert.Equal(WebcamOutputMode.VirtualCameraWin11, win11.OutputMode);
        win11.Start(CameraLens.Back);
        Assert.True(win11.IsStreaming);
        Assert.Equal(CameraLens.Front, win11.ToggleLens());
        win11.Stop();
        Assert.False(win11.IsStreaming);

        var win10 = new WebcamSessionController(supportsVirtualCamera: false);
        Assert.Equal(WebcamOutputMode.PreviewOnly, win10.OutputMode);
    }
}
