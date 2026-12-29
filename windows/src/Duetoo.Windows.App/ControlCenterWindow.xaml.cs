using System.Windows;
using System.Windows.Controls;
using Duetoo.Core.Protocol;
using Duetoo.Core.Ui;

namespace Duetoo.Windows.App;

public partial class ControlCenterWindow : Window
{
    private readonly ControlCenterViewModel _viewModel;
    private bool _allowExit;

    public ControlCenterWindow(ControlCenterViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        HostNameLabel.Text = _viewModel.HostDisplayName;
        SettingsInfoText.Text =
            $"Host Name : {_viewModel.HostDisplayName}\n" +
            $"Protocol  : {ProtocolConstants.Magic} v{ProtocolConstants.ProtocolVersion}\n" +
            $"TCP Port  : {ProtocolConstants.DefaultTcpPort} (Wi-Fi + USB adb reverse)\n" +
            $"mDNS      : {ProtocolConstants.MdnsServiceType}";
        Closing += OnWindowClosing;
    }

    public void PrepareForExit() => _allowExit = true;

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
        _viewModel.ActiveTab = Enum.TryParse<ControlCenterTab>(tag, out var parsed)
            ? parsed
            : ControlCenterTab.Displays;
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
