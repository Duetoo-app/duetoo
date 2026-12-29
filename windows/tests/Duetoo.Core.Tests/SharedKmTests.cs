using Duetoo.Core.Features;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class SharedKmTests
{
    [Fact]
    public void StateMachine_EnforcesDwell_Suppression_AndPanicEscape()
    {
        var sm = new SharedKmStateMachine();
        Assert.False(sm.OnCursorAtEdge("tab-1", 1000, dwellMs: 120));
        Assert.Equal(SharedKmMode.EdgeArmed, sm.Mode);

        Assert.False(sm.OnCursorAtEdge("tab-1", 1050, dwellMs: 120));
        Assert.True(sm.OnCursorAtEdge("tab-1", 1150, dwellMs: 120));
        Assert.Equal(SharedKmMode.Remote, sm.Mode);
        Assert.Equal("tab-1", sm.ActiveDeviceId);

        sm.OnPanicEscape();
        Assert.Equal(SharedKmMode.Local, sm.Mode);
        Assert.Null(sm.ActiveDeviceId);

        sm.SetExtendedDisplayActive(true);
        Assert.Equal(SharedKmMode.Suppressed, sm.Mode);
        Assert.False(sm.OnCursorAtEdge("tab-1", 2000, dwellMs: 0));
    }
}
