namespace Duetoo.Core.Display;

public enum VirtualDisplayDriverStatus
{
    NotInstalled,
    Installed,
    VersionMismatch,
    Error,
}

public sealed record VirtualMonitorDescriptor(
    string MonitorId,
    int Width,
    int Height,
    int RefreshHz,
    int Dpi);

public interface IVirtualDisplayProvider : IDisposable
{
    VirtualDisplayDriverStatus GetStatus();
    bool TryPlugMonitor(VirtualMonitorDescriptor descriptor, out string? error);
    bool UnplugMonitor(string monitorId);
    void UnplugAll();
}

/// <summary>
/// Safe fallback when <c>DuetooIdd</c> is not installed: Mirror mode stays 100% functional
/// and Extend reports an actionable status instead of crashing (Spec 035 US2).
/// </summary>
public sealed class UnavailableVirtualDisplayProvider : IVirtualDisplayProvider
{
    public VirtualDisplayDriverStatus GetStatus() => VirtualDisplayDriverStatus.NotInstalled;

    public bool TryPlugMonitor(VirtualMonitorDescriptor descriptor, out string? error)
    {
        ArgumentNullException.ThrowIfNull(descriptor);
        error = "Duetoo Virtual Display driver (DuetooIdd) is not installed. Use Mirror mode or run install-driver.ps1.";
        return false;
    }

    public bool UnplugMonitor(string monitorId) => false;

    public void UnplugAll()
    {
    }

    public void Dispose()
    {
    }
}

/// <summary>
/// Tracks active virtual monitors and ensures deterministic unplug on disconnect/exit.
/// </summary>
public sealed class VirtualDisplayCoordinator
{
    private readonly object _gate = new();
    private readonly IVirtualDisplayProvider _provider;
    private readonly Dictionary<string, VirtualMonitorDescriptor> _monitors = new(StringComparer.Ordinal);

    public VirtualDisplayCoordinator(IVirtualDisplayProvider provider)
    {
        _provider = provider ?? throw new ArgumentNullException(nameof(provider));
    }

    public VirtualDisplayDriverStatus DriverStatus => _provider.GetStatus();

    public int ActiveMonitorCount
    {
        get
        {
            lock (_gate)
            {
                return _monitors.Count;
            }
        }
    }

    public bool TryAttach(VirtualMonitorDescriptor descriptor, out string? error)
    {
        ArgumentNullException.ThrowIfNull(descriptor);
        lock (_gate)
        {
            if (_monitors.ContainsKey(descriptor.MonitorId))
            {
                error = null;
                return true;
            }

            if (_provider.TryPlugMonitor(descriptor, out error))
            {
                _monitors[descriptor.MonitorId] = descriptor;
                return true;
            }

            return false;
        }
    }

    public bool Detach(string monitorId)
    {
        lock (_gate)
        {
            if (!_monitors.Remove(monitorId))
            {
                return false;
            }

            return _provider.UnplugMonitor(monitorId);
        }
    }

    public void DetachAll()
    {
        lock (_gate)
        {
            _monitors.Clear();
            _provider.UnplugAll();
        }
    }
}
