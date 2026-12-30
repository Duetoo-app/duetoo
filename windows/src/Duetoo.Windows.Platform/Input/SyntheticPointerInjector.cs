using Duetoo.Core.Input;
using Duetoo.Core.Pairing;

namespace Duetoo.Windows.Platform.Input;

/// <summary>
/// Permission-gated touch &amp; Windows Ink pen injector contract (Spec 036).
/// Enforces Spec 012 / Spec 028 D3=A: drops every event when permission is ViewOnly.
/// </summary>
public interface IPointerInjector : IDisposable
{
    bool InjectPen(PenEvent penEvent, MonitorRect bounds, DevicePermission permission);
    void ReleaseAll();
}

/// <summary>
/// Pure-policy guard wrapping any Win32 <c>InjectSyntheticPointerInput</c> backend
/// so permission downgrades immediately release active contacts.
/// </summary>
public sealed class PermissionGatedPointerInjector : IPointerInjector
{
    private readonly IPointerInjector _inner;
    private bool _hasActiveContact;

    public PermissionGatedPointerInjector(IPointerInjector inner)
    {
        _inner = inner ?? throw new ArgumentNullException(nameof(inner));
    }

    public bool InjectPen(PenEvent penEvent, MonitorRect bounds, DevicePermission permission)
    {
        ArgumentNullException.ThrowIfNull(penEvent);
        if (permission != DevicePermission.Control)
        {
            if (_hasActiveContact)
            {
                _inner.ReleaseAll();
                _hasActiveContact = false;
            }

            return false;
        }

        _hasActiveContact = penEvent.Action is PenAction.HoverEnter or PenAction.HoverMove or PenAction.Down or PenAction.Move;
        return _inner.InjectPen(penEvent, bounds, permission);
    }

    public void ReleaseAll()
    {
        _hasActiveContact = false;
        _inner.ReleaseAll();
    }

    public void Dispose()
    {
        ReleaseAll();
        _inner.Dispose();
    }
}
