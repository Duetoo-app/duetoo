using Duetoo.Core.Features;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class ClipboardSyncTests
{
    [Fact]
    public void Policy_SuppressesEchoAndHonorsExcludedFlagAndModes()
    {
        var policy = new ClipboardSyncPolicy(maxBytes: 64) { Mode = ClipboardSyncMode.Bidirectional };

        Assert.False(policy.ShouldSendOutbound("secret", excludedBySourceApp: true));
        Assert.True(policy.ShouldSendOutbound("hello", excludedBySourceApp: false));
        Assert.False(policy.ShouldSendOutbound("hello", excludedBySourceApp: false));

        Assert.True(policy.ShouldApplyInbound("from-android"));
        // Echo back from WM_CLIPBOARDUPDATE must be suppressed.
        Assert.False(policy.ShouldSendOutbound("from-android", excludedBySourceApp: false));

        Assert.False(policy.ShouldApplyInbound(new string('x', 100)));

        policy.Mode = ClipboardSyncMode.Off;
        Assert.False(policy.ShouldSendOutbound("new-text", excludedBySourceApp: false));
        Assert.False(policy.ShouldApplyInbound("new-text"));
    }
}
