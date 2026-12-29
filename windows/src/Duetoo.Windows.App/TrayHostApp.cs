using System.Drawing;
using System.Runtime.Versioning;
using System.Windows.Forms;
using Duetoo.Core.Ui;

namespace Duetoo.Windows.App;

/// <summary>
/// Hybrid Windows System Tray + Control Center host (1:1 macOS Spec 030 equivalent)
/// using the real Duetoo icon from embedded <c>Assets/Duetoo.ico</c>.
/// </summary>
[SupportedOSPlatform("windows10.0.19041.0")]
internal static class TrayHostApp
{
    public static int Run(CancellationTokenSource serverCts, Task serverTask)
    {
        var vm = new ControlCenterViewModel { HostDisplayName = Environment.MachineName };
        var app = new System.Windows.Application();
        var window = new ControlCenterWindow(vm);

        using var icon = LoadAppIcon();
        using var trayIcon = new NotifyIcon
        {
            Icon = icon,
            Text = ControlCenterViewModel.TrayTooltip,
            Visible = true,
        };

        var menu = new ContextMenuStrip();
        menu.Items.Add("Open Control Center", null, (_, _) => ShowWindow(window));
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit Duetoo", null, (_, _) =>
        {
            window.PrepareForExit();
            serverCts.Cancel();
            trayIcon.Visible = false;
            app.Shutdown();
        });
        trayIcon.ContextMenuStrip = menu;
        trayIcon.DoubleClick += (_, _) => ShowWindow(window);

        app.Run(window);
        try
        {
            serverTask.Wait(TimeSpan.FromSeconds(2));
        }
        catch (AggregateException)
        {
            // Clean shutdown.
        }

        return 0;
    }

    private static Icon LoadAppIcon()
    {
        try
        {
            var info = System.Windows.Application.GetResourceStream(new Uri("pack://application:,,,/Assets/Duetoo.ico"));
            if (info?.Stream is not null)
            {
                return new Icon(info.Stream);
            }
        }
        catch (Exception)
        {
            // Fallback to default icon if resource stream fails.
        }

        return (Icon)SystemIcons.Application.Clone();
    }

    private static void ShowWindow(ControlCenterWindow window)
    {
        window.Show();
        window.WindowState = System.Windows.WindowState.Normal;
        window.Activate();
    }
}
