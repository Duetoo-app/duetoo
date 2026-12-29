using Duetoo.Core.Display;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class VirtualDisplayTests
{
    [Fact]
    public void UnavailableProvider_ReturnsNotInstalledAndActionableError()
    {
        using var provider = new UnavailableVirtualDisplayProvider();
        var coordinator = new VirtualDisplayCoordinator(provider);

        Assert.Equal(VirtualDisplayDriverStatus.NotInstalled, coordinator.DriverStatus);
        var ok = coordinator.TryAttach(new VirtualMonitorDescriptor("tab-1", 1920, 1080, 60, 144), out var error);
        Assert.False(ok);
        Assert.NotNull(error);
        Assert.Contains("Mirror mode", error, StringComparison.Ordinal);
        Assert.Equal(0, coordinator.ActiveMonitorCount);
    }

    [Fact]
    public void Coordinator_ManagesMultipleIndependentMonitors()
    {
        using var fake = new FakeVirtualDisplayProvider();
        var coordinator = new VirtualDisplayCoordinator(fake);

        Assert.True(coordinator.TryAttach(new VirtualMonitorDescriptor("tab-1", 2560, 1600, 60, 220), out _));
        Assert.True(coordinator.TryAttach(new VirtualMonitorDescriptor("tab-2", 1920, 1200, 60, 160), out _));
        Assert.Equal(2, coordinator.ActiveMonitorCount);

        Assert.True(coordinator.Detach("tab-1"));
        Assert.Equal(1, coordinator.ActiveMonitorCount);

        coordinator.DetachAll();
        Assert.Equal(0, coordinator.ActiveMonitorCount);
        Assert.Equal(1, fake.UnplugAllCalls);
    }

    private sealed class FakeVirtualDisplayProvider : IVirtualDisplayProvider
    {
        public int UnplugAllCalls { get; private set; }
        public VirtualDisplayDriverStatus GetStatus() => VirtualDisplayDriverStatus.Installed;
        public bool TryPlugMonitor(VirtualMonitorDescriptor descriptor, out string? error)
        {
            error = null;
            return true;
        }
        public bool UnplugMonitor(string monitorId) => true;
        public void UnplugAll() => UnplugAllCalls++;
        public void Dispose()
        {
        }
    }
}
