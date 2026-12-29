using Duetoo.Core.Pairing;
using Duetoo.Core.Protocol;
using Duetoo.Core.Video;

namespace Duetoo.Core.Ui;

/// <summary>
/// Matches macOS Spec 030 Control Center tabs 1:1.
/// </summary>
public enum ControlCenterTab
{
    Displays,
    Devices,
    FileDrop,
    Clipboard,
    Settings,
}

public sealed record DeviceHubCard(
    string DeviceIdHex,
    string DisplayName,
    bool IsConnected,
    string TransportLabel,
    int? BatteryPercent,
    DisplayMode DisplayMode,
    DevicePermission Permission);

/// <summary>
/// Pure MVVM state model shared by the Windows System Tray + Control Center window (Spec 043).
/// </summary>
public sealed class ControlCenterViewModel
{
    public const ushort DeviceHubCapabilityId = ProtocolConstants.CapDeviceHub;
    public const string TrayTooltip = "Duetoo — Connected Desktop Host";

    private readonly List<DeviceHubCard> _devices = [];

    public ControlCenterTab ActiveTab { get; set; } = ControlCenterTab.Displays;
    public bool MinimizeToTrayOnClose { get; set; } = true;
    public bool LaunchAtStartup { get; set; }
    public string HostDisplayName { get; set; } = "Windows PC";
    public IReadOnlyList<DeviceHubCard> Devices => _devices.ToArray();

    public void UpsertDevice(DeviceHubCard card)
    {
        ArgumentNullException.ThrowIfNull(card);
        var idx = _devices.FindIndex(d => string.Equals(d.DeviceIdHex, card.DeviceIdHex, StringComparison.OrdinalIgnoreCase));
        if (idx >= 0)
        {
            _devices[idx] = card;
        }
        else
        {
            _devices.Add(card);
        }
    }

    public bool RemoveDevice(string deviceIdHex) =>
        _devices.RemoveAll(d => string.Equals(d.DeviceIdHex, deviceIdHex, StringComparison.OrdinalIgnoreCase)) > 0;
}
