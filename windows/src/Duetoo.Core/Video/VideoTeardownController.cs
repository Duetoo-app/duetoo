namespace Duetoo.Core.Video;

/// <summary>
/// Serialized lifecycle guard ensuring video capture/encode start and stop operations
/// never race or leak resources across concurrent disconnects (Spec 011 / Spec 034).
/// </summary>
public sealed class VideoTeardownController
{
    private readonly object _gate = new();
    private readonly HashSet<string> _activeSessions = new(StringComparer.Ordinal);

    public int ActiveCount
    {
        get
        {
            lock (_gate)
            {
                return _activeSessions.Count;
            }
        }
    }

    public bool TryStart(string sessionId, Action startAction)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(sessionId);
        ArgumentNullException.ThrowIfNull(startAction);
        lock (_gate)
        {
            if (!_activeSessions.Add(sessionId))
            {
                return false;
            }

            try
            {
                startAction();
                return true;
            }
            catch
            {
                _activeSessions.Remove(sessionId);
                throw;
            }
        }
    }

    public bool Stop(string sessionId, Action stopAction)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(sessionId);
        ArgumentNullException.ThrowIfNull(stopAction);
        lock (_gate)
        {
            if (!_activeSessions.Remove(sessionId))
            {
                return false;
            }

            stopAction();
            return true;
        }
    }

    public int StopAll(Action<string> stopAction)
    {
        ArgumentNullException.ThrowIfNull(stopAction);
        lock (_gate)
        {
            var ids = _activeSessions.ToList();
            _activeSessions.Clear();
            foreach (var id in ids)
            {
                stopAction(id);
            }

            return ids.Count;
        }
    }
}
