using Duetoo.Core.Pairing;
using Duetoo.Core.Ui;
using Duetoo.Core.Video;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class ControlCenterTests
{
    [Fact]
    public void ViewModel_ManagesTabsAndDeviceHubCards()
    {
        var vm = new ControlCenterViewModel();
        Assert.Equal(ControlCenterTab.Displays, vm.ActiveTab);
        Assert.True(vm.MinimizeToTrayOnClose);

        var card = new DeviceHubCard("abc123", "MatePad Pro", true, "USB", 88, DisplayMode.Mirror, DevicePermission.ViewOnly);
        vm.UpsertDevice(card);
        Assert.Single(vm.Devices);

        vm.UpsertDevice(card with { Permission = DevicePermission.Control, DisplayMode = DisplayMode.Extend });
        Assert.Single(vm.Devices);
        Assert.Equal(DevicePermission.Control, vm.Devices[0].Permission);
        Assert.Equal(DisplayMode.Extend, vm.Devices[0].DisplayMode);

        Assert.True(vm.RemoveDevice("abc123"));
        Assert.Empty(vm.Devices);
    }
}
