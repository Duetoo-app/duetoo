using Duetoo.Core.Protocol;

namespace Duetoo.Core.Features;

public enum SharedKmMode
{
    Local,
    EdgeArmed,
    Remote,
    Suppressed,
}

public enum ScreenEdge
{
    Left,
    Right,
    Top,
    Bottom,
}

/// <summary>
/// Edge-crossing handoff state machine for <c>0x0032 SHARED_KM</c> (Spec 041) with
/// dwell threshold, Extended Display suppression, and mandatory panic escape.
/// </summary>
public sealed class SharedKmStateMachine
{
    public const ushort CapabilityId = ProtocolConstants.CapSharedKm;
    public const long DefaultDwellMs = 120;

    private long? _edgeEnterMs;
    public SharedKmMode Mode { get; private set; } = SharedKmMode.Local;
    public string? ActiveDeviceId { get; private set; }
    public bool ExtendedDisplayActive { get; private set; }

    public void SetExtendedDisplayActive(bool active)
    {
        ExtendedDisplayActive = active;
        if (active)
        {
            Mode = SharedKmMode.Suppressed;
            ActiveDeviceId = null;
            _edgeEnterMs = null;
        }
        else if (Mode == SharedKmMode.Suppressed)
        {
            Mode = SharedKmMode.Local;
        }
    }

    public bool OnCursorAtEdge(string deviceId, long nowMs, long dwellMs = DefaultDwellMs)
    {
        if (ExtendedDisplayActive || Mode == SharedKmMode.Suppressed)
        {
            return false;
        }

        if (Mode == SharedKmMode.Remote)
        {
            return true;
        }

        if (_edgeEnterMs is null)
        {
            _edgeEnterMs = nowMs;
            Mode = SharedKmMode.EdgeArmed;
            return false;
        }

        if (nowMs - _edgeEnterMs.Value >= dwellMs)
        {
            Mode = SharedKmMode.Remote;
            ActiveDeviceId = deviceId;
            return true;
        }

        return false;
    }

    public void OnCursorLeftEdge()
    {
        if (Mode == SharedKmMode.EdgeArmed)
        {
            _edgeEnterMs = null;
            Mode = SharedKmMode.Local;
        }
    }

    public void OnPanicEscape() => ReleaseToLocal();

    public void OnPeerDisconnected() => ReleaseToLocal();

    public void ReleaseToLocal()
    {
        _edgeEnterMs = null;
        ActiveDeviceId = null;
        Mode = ExtendedDisplayActive ? SharedKmMode.Suppressed : SharedKmMode.Local;
    }
}
