using System.Windows;
using System.Windows.Media;
using Duetoo.Core.Protocol;
using Duetoo.Core.Ui;
using Duetoo.Windows.Platform.Security;

namespace Duetoo.Windows.App;

public partial class ControlCenterWindow : Window
{
    private readonly ControlCenterViewModel _viewModel;
    private readonly DpapiTrustedDeviceStore _trustedStore = new();
    private bool _allowExit;

    public ControlCenterWindow(ControlCenterViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        HostNameLabel.Text = _viewModel.HostDisplayName;
        SettingsInfoText.Text =
            $"Host Name   : {_viewModel.HostDisplayName}\n" +
            $"Protocol    : {ProtocolConstants.Magic} v{ProtocolConstants.ProtocolVersion} (P-256 + ChaCha20-Poly1305)\n" +
            $"TCP Port    : {ProtocolConstants.DefaultTcpPort} (Wi-Fi + USB adb reverse)\n" +
            $"mDNS        : {ProtocolConstants.MdnsServiceType}\n" +
            $"Trust Store : Windows DPAPI (%LOCALAPPDATA%\\Duetoo)";
        RefreshTrustedDevices();
        SetActiveNav("Displays");
        Closing += OnWindowClosing;
    }

    public void PrepareForExit() => _allowExit = true;

    public void RefreshTrustedDevices()
    {
        var devices = _trustedStore.List();
        if (devices.Count == 0)
        {
            DevicesHeaderText.Text = "Paired Devices (0)";
            DevicesListText.Text = "No devices paired yet. Open Duetoo on your Android tablet on the same Wi-Fi or connect via USB.";
            return;
        }

        DevicesHeaderText.Text = $"Paired Devices ({devices.Count})";
        DevicesListText.Text = string.Join("\n", devices.Select(d =>
            $"•  {d.DisplayName}  —  {d.Permission}  (last seen {d.LastSeenUtc:yyyy-MM-dd HH:mm} UTC)"));
    }

    private void OnTabClicked(object sender, RoutedEventArgs e)
    {
        if (sender is not System.Windows.Controls.Button { Tag: string tag })
        {
            return;
        }

        TabDisplays.Visibility = tag == "Displays" ? Visibility.Visible : Visibility.Collapsed;
        TabDevices.Visibility = tag == "Devices" ? Visibility.Visible : Visibility.Collapsed;
        TabFileDrop.Visibility = tag == "FileDrop" ? Visibility.Visible : Visibility.Collapsed;
        TabClipboard.Visibility = tag == "Clipboard" ? Visibility.Visible : Visibility.Collapsed;
        TabSettings.Visibility = tag == "Settings" ? Visibility.Visible : Visibility.Collapsed;
        SetActiveNav(tag);
        if (tag == "Devices")
        {
            RefreshTrustedDevices();
        }

        _viewModel.ActiveTab = Enum.TryParse<ControlCenterTab>(tag, out var parsed)
            ? parsed
            : ControlCenterTab.Displays;
    }

    private void SetActiveNav(string activeTag)
    {
        var activeBrush = (System.Windows.Media.Brush)FindResource("SidebarActiveBrush");
        var creamBrush = (System.Windows.Media.Brush)FindResource("CreamBrush");
        var mutedBrush = (System.Windows.Media.Brush)FindResource("MutedBrush");
        var navs = new[] { NavDisplays, NavDevices, NavFileDrop, NavClipboard, NavSettings };
        foreach (var btn in navs)
        {
            var isActive = string.Equals(btn.Tag as string, activeTag, StringComparison.Ordinal);
            btn.Background = isActive ? activeBrush : System.Windows.Media.Brushes.Transparent;
            btn.Foreground = isActive ? creamBrush : mutedBrush;
            btn.FontWeight = isActive ? FontWeights.SemiBold : FontWeights.Medium;
        }
    }

    private void OnWindowClosing(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        if (!_allowExit && _viewModel.MinimizeToTrayOnClose)
        {
            e.Cancel = true;
            Hide();
        }
    }
}
