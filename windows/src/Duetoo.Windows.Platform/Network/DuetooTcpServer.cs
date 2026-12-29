using System.Net;
using System.Net.Sockets;
using Duetoo.Core.Protocol;

namespace Duetoo.Windows.Platform.Network;

public enum DuetooTransportKind
{
    Wifi,
    UsbCable,
}

public sealed class DuetooTcpServer : IDisposable
{
    private readonly TcpListener _listener;
    private readonly int _port;
    private CancellationTokenSource? _cts;

    public DuetooTcpServer(int port = ProtocolConstants.DefaultTcpPort)
    {
        _port = port;
        _listener = new TcpListener(IPAddress.IPv6Any, _port);
        _listener.Server.DualMode = true;
    }

    public int Port => _port;

    public static DuetooTransportKind ClassifyTransport(EndPoint? remoteEndPoint)
    {
        if (remoteEndPoint is IPEndPoint ip && IPAddress.IsLoopback(ip.Address))
        {
            return DuetooTransportKind.UsbCable;
        }

        return DuetooTransportKind.Wifi;
    }

    public async Task StartAsync(
        Func<TcpClient, DuetooTransportKind, CancellationToken, Task> onClientConnected,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(onClientConnected);
        _cts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        _listener.Start();

        try
        {
            while (!_cts.IsCancellationRequested)
            {
                var client = await _listener.AcceptTcpClientAsync(_cts.Token).ConfigureAwait(false);
                client.NoDelay = true;
                var kind = ClassifyTransport(client.Client.RemoteEndPoint);
                _ = Task.Run(() => onClientConnected(client, kind, _cts.Token), _cts.Token);
            }
        }
        catch (OperationCanceledException)
        {
            // Clean shutdown.
        }
    }

    public void Stop()
    {
        _cts?.Cancel();
        _listener.Stop();
    }

    public void Dispose()
    {
        Stop();
        _cts?.Dispose();
    }
}
