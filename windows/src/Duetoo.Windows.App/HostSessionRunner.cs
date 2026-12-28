using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.Versioning;
using Duetoo.Core.Crypto;
using Duetoo.Core.Pairing;
using Duetoo.Core.Protocol;
using Duetoo.Core.Video;
using Duetoo.Core.Wire;
using Duetoo.Windows.Platform.Capture;
using Duetoo.Windows.Platform.Display;
using Duetoo.Windows.Platform.Network;
using Duetoo.Windows.Platform.Security;

namespace Duetoo.Windows.App;

[SupportedOSPlatform("windows10.0.19041.0")]
internal sealed class HostSessionRunner
{
    private readonly DotNetCryptoProvider _crypto = new();
    private readonly HostIdentityRecord _identity;
    private readonly DpapiTrustedDeviceStore _trustedStore = new();
    private readonly string _hostName;

    public HostSessionRunner()
    {
        _identity = DpapiHostIdentityStore.LoadOrCreate(_crypto);
        _hostName = Environment.MachineName;
    }

    public async Task RunAsync(CancellationToken cancellationToken)
    {
        var hostIdHex = Convert.ToHexString(_identity.HostId).ToLowerInvariant();
        Console.WriteLine("================================================");
        Console.WriteLine($" Duetoo Windows Host (Live MVP)");
        Console.WriteLine($" PC Name : {_hostName}");
        Console.WriteLine($" Host ID : {hostIdHex}");
        Console.WriteLine($" Port    : TCP {ProtocolConstants.DefaultTcpPort} (Wi-Fi + USB adb reverse)");
        PrintLocalAddresses();
        Console.WriteLine("================================================");
        Console.WriteLine("Waiting for Android Duetoo app... (Press Ctrl+C to quit)");

        using var mdns = new DnsSdAdvertiser();
        var mdnsStatus = mdns.Register(_hostName, hostIdHex);
        Console.WriteLine(mdns.IsRegistered
            ? $"[mDNS] Advertising _duetoo._tcp.local (status={mdnsStatus})"
            : $"[mDNS] Registration unavailable (status={mdnsStatus}); manual IP/USB still work.");

        using var server = new DuetooTcpServer(ProtocolConstants.DefaultTcpPort);
        await server.StartAsync(HandleClientAsync, cancellationToken).ConfigureAwait(false);
    }

    private async Task HandleClientAsync(TcpClient client, DuetooTransportKind transport, CancellationToken ct)
    {
        using (client)
        {
            var remote = client.Client.RemoteEndPoint?.ToString() ?? "unknown";
            Console.WriteLine($"[conn] Client connected from {remote} ({transport})");
            var stream = client.GetStream();
            try
            {
                var hello = await ReadHelloAsync(stream, ct).ConfigureAwait(false);
                if (hello is null)
                {
                    Console.WriteLine("[conn] Invalid or closed HELLO.");
                    return;
                }

                Console.WriteLine($"[hello] v{hello.Version} {hello.WidthPx}x{hello.HeightPx} @{hello.DensityDpi}dpi");
                if (hello.Version != HandshakeWire.ProtocolVersion)
                {
                    var errCode = hello.Version == 1 ? HandshakeWire.ErrAuthRequired : HandshakeWire.ErrUnsupportedVersion;
                    await stream.WriteAsync(HandshakeWire.EncodeError(errCode), ct).ConfigureAwait(false);
                    return;
                }

                var identFrame = await ReadDautFrameAsync(stream, ct).ConfigureAwait(false);
                if (identFrame is null || identFrame.Type != DautFrameType.Ident)
                {
                    Console.WriteLine("[auth] Expected IDENT frame.");
                    return;
                }

                var ident = AuthFrameWire.DecodeIdent(identFrame.Payload);
                if (ident is null)
                {
                    Console.WriteLine("[auth] Malformed IDENT payload.");
                    return;
                }

                var deviceIdHex = Convert.ToHexString(ident.DeviceId).ToLowerInvariant();
                Console.WriteLine($"[auth] Device '{ident.Name}' ({deviceIdHex[..8]}...)");

                var sessionCrypto = await PerformFirstPairAsync(stream, identFrame.Payload, ident, deviceIdHex, ct).ConfigureAwait(false);
                if (sessionCrypto is null)
                {
                    return;
                }

                using var _ = new CleanupAction(sessionCrypto.Zeroize);
                var monitors = DisplayCatalog.EnumerateMonitors();
                var primary = monitors.FirstOrDefault(m => m.IsPrimary) ?? monitors.FirstOrDefault();
                if (primary is null)
                {
                    Console.WriteLine("[session] No active monitors found to capture.");
                    return;
                }

                var captureWidth = Math.Max(2, primary.Bounds.Width & ~1);
                var captureHeight = Math.Max(2, primary.Bounds.Height & ~1);
                var linkKind = transport == DuetooTransportKind.UsbCable ? LinkKind.Usb : LinkKind.Wifi;
                var targetFps = 30;
                var targetBps = BitratePlanner.TargetBps(captureWidth, captureHeight, targetFps, QualityPreset.Balanced, linkKind, StreamCodec.Avc);

                var chosen = HandshakeWire.ChooseBestAvcProfile(hello.Profiles);
                var ack = new HelloAck(
                    HandshakeWire.ProtocolVersion,
                    (ushort)captureWidth,
                    (ushort)captureHeight,
                    chosen.Profile,
                    chosen.Level,
                    (byte)targetFps);
                await stream.WriteAsync(HandshakeWire.EncodeAck(ack), ct).ConfigureAwait(false);
                await stream.WriteAsync(DisplayModeFrame.Encode(DisplayMode.Mirror), ct).ConfigureAwait(false);
                Console.WriteLine($"[session] ENCRYPTED + LIVE MIRROR started ({captureWidth}x{captureHeight} @{targetFps}fps, {targetBps / 1_000_000.0:F1} Mbps, {transport}).");

                using var sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                var writeGate = new SemaphoreSlim(1, 1);

                var readTask = Task.Run(async () =>
                {
                    var drain = new byte[2048];
                    try
                    {
                        while (!sessionCts.IsCancellationRequested)
                        {
                            var n = await stream.ReadAsync(drain, sessionCts.Token).ConfigureAwait(false);
                            if (n == 0)
                            {
                                break;
                            }
                        }
                    }
                    catch (Exception ex) when (ex is IOException or OperationCanceledException or SocketException)
                    {
                        // Peer closed.
                    }
                    finally
                    {
                        await sessionCts.CancelAsync().ConfigureAwait(false);
                    }
                }, sessionCts.Token);

                using var capture = new WindowsGdiCapture(primary, targetFps);
                using var encoder = new OpenH264VideoEncoder();
                encoder.Configure(new VideoEncoderConfig(captureWidth, captureHeight, targetFps, targetBps, 5, StreamCodec.Avc));

                await capture.StartAsync(async frame =>
                {
                    var packet = encoder.Encode(frame);
                    if (packet is null || packet.AnnexBPayload.IsEmpty)
                    {
                        return;
                    }

                    await writeGate.WaitAsync(sessionCts.Token).ConfigureAwait(false);
                    try
                    {
                        var (nonce, ctBytes) = sessionCrypto.Seal(EncryptedRecordKind.Video, packet.AnnexBPayload.Span);
                        var wireRecord = EncryptedRecordWire.EncodeVideo(nonce, ctBytes);
                        await stream.WriteAsync(wireRecord, sessionCts.Token).ConfigureAwait(false);
                    }
                    finally
                    {
                        writeGate.Release();
                    }
                }, sessionCts.Token).ConfigureAwait(false);

                await readTask.ConfigureAwait(false);
                Console.WriteLine("[session] Mirror session closed cleanly.");
            }
            catch (Exception ex) when (ex is IOException or OperationCanceledException or SocketException)
            {
                Console.WriteLine($"[conn] Disconnected: {ex.Message}");
            }
        }
    }

    private async Task<SessionCryptoState?> PerformFirstPairAsync(
        NetworkStream stream,
        byte[] identPayload,
        IdentPayload ident,
        string deviceIdHex,
        CancellationToken ct)
    {
        var nonceH = _crypto.RandomBytes(32);
        var ephHPriv = _crypto.GeneratePrivateKey();
        var ephHPub = _crypto.PublicKeyFromPrivate(ephHPriv);
        var offerPayload = AuthFrameWire.EncodeOffer(_identity.HostId, _identity.PublicKey, nonceH, ephHPub, _hostName);
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.Offer, offerPayload)), ct).ConfigureAwait(false);

        var revealFrame = await ReadDautFrameAsync(stream, ct).ConfigureAwait(false);
        if (revealFrame is null || revealFrame.Type != DautFrameType.Reveal)
        {
            Console.WriteLine("[auth] Expected REVEAL frame.");
            return null;
        }

        var reveal = AuthFrameWire.DecodeReveal(revealFrame.Payload);
        if (reveal is null)
        {
            Console.WriteLine("[auth] Malformed REVEAL payload.");
            return null;
        }

        var expectedCommit = PairingCrypto.Commitment(_crypto, ident.DeviceId, ident.DevicePub, ident.NonceC, ident.Name, reveal.EphC);
        if (!PairingCrypto.ConstantTimeEquals(expectedCommit, ident.Commit))
        {
            Console.WriteLine("[auth] Commitment mismatch — rejecting.");
            return null;
        }

        var transcript = PairingCrypto.Transcript(_crypto, identPayload, offerPayload, reveal.EphC);
        var deviceSigMsg = PairingCrypto.DeviceSigMessage(transcript);
        if (!_crypto.Verify(ident.DevicePub, deviceSigMsg, reveal.SignatureC))
        {
            Console.WriteLine("[auth] Device signature verification failed.");
            return null;
        }

        var sas = PairingCrypto.SasDigits(_crypto, transcript);
        Console.WriteLine($"[PAIR] Device '{ident.Name}' wants to pair.");
        Console.WriteLine($"[PAIR] 6-digit code: >>> {PairingCrypto.FormatSas(sas)} <<<");
        Console.Write("[PAIR] Accept pairing? [y/N]: ");
        var line = Console.ReadLine()?.Trim();
        if (!string.Equals(line, "y", StringComparison.OrdinalIgnoreCase) &&
            !string.Equals(line, "yes", StringComparison.OrdinalIgnoreCase))
        {
            Console.WriteLine("[PAIR] Denied by user.");
            await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.Abort, [1])), ct).ConfigureAwait(false);
            return null;
        }

        var sharedZ = _crypto.SharedSecret(ephHPriv, reveal.EphC);
        var sessionKey = PairingCrypto.SessionKey(_crypto, sharedZ, ident.NonceC, nonceH);
        var kRoot = TransportCrypto.RootFromSessionKey(_crypto, sessionKey, transcript);
        var acceptMac = PairingCrypto.AcceptMac(_crypto, sessionKey, transcript, DevicePermission.ViewOnly, trusted: true);
        var hostSigMsg = PairingCrypto.HostSigMessage(transcript, DevicePermission.ViewOnly, trusted: true);
        var hostSig = _crypto.Sign(_identity.PrivateKey, hostSigMsg);
        var acceptPayload = AuthFrameWire.EncodeAccept(acceptMac, hostSig, (byte)DevicePermission.ViewOnly, trusted: true);
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.Accept, acceptPayload)), ct).ConfigureAwait(false);

        var sessionCrypto = new SessionCryptoState(_crypto, _crypto, kRoot, roleIsHost: true);
        var cryptoOnHost = sessionCrypto.SealConfirm([1, 1]);
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.CryptoOn, cryptoOnHost)), ct).ConfigureAwait(false);

        var cryptoOnDevFrame = await ReadDautFrameAsync(stream, ct).ConfigureAwait(false);
        if (cryptoOnDevFrame is null || cryptoOnDevFrame.Type != DautFrameType.CryptoOn)
        {
            Console.WriteLine("[auth] Expected CRYPTO_ON from device.");
            return null;
        }

        _ = sessionCrypto.OpenConfirm(cryptoOnDevFrame.Payload);
        _trustedStore.Upsert(new TrustedDeviceRecord(
            deviceIdHex,
            ident.Name,
            ident.DevicePub,
            DevicePermission.ViewOnly,
            1,
            DateTimeOffset.UtcNow));
        Console.WriteLine($"[PAIR] Paired & saved '{ident.Name}' in DPAPI trusted store (View-only).");
        return sessionCrypto;
    }

    private static async Task<HelloMessage?> ReadHelloAsync(NetworkStream stream, CancellationToken ct)
    {
        var buffer = new List<byte>(64);
        var chunk = new byte[256];
        while (buffer.Count < 540)
        {
            var n = await stream.ReadAsync(chunk, ct).ConfigureAwait(false);
            if (n == 0)
            {
                return null;
            }

            for (var i = 0; i < n; i++)
            {
                buffer.Add(chunk[i]);
            }

            var res = HandshakeWire.DecodeHello(buffer.ToArray());
            if (res.Status == HelloDecodeStatus.Ready)
            {
                return res.Message;
            }

            if (res.Status == HelloDecodeStatus.Rejected)
            {
                return null;
            }
        }

        return null;
    }

    private static async Task<DautFrame?> ReadDautFrameAsync(NetworkStream stream, CancellationToken ct)
    {
        var header = new byte[7];
        if (!await ReadExactAsync(stream, header, ct).ConfigureAwait(false))
        {
            return null;
        }

        var len = (header[5] << 8) | header[6];
        if (len > AuthFrameWire.MaxPayload)
        {
            return null;
        }

        var payload = new byte[len];
        if (len > 0 && !await ReadExactAsync(stream, payload, ct).ConfigureAwait(false))
        {
            return null;
        }

        var full = new byte[7 + len];
        header.CopyTo(full, 0);
        payload.CopyTo(full, 7);
        var res = AuthFrameWire.Decode(full);
        return res.Status == DautDecodeStatus.Ready ? res.Frame : null;
    }

    private static async Task<bool> ReadExactAsync(NetworkStream stream, byte[] buffer, CancellationToken ct)
    {
        var offset = 0;
        while (offset < buffer.Length)
        {
            var n = await stream.ReadAsync(buffer.AsMemory(offset), ct).ConfigureAwait(false);
            if (n == 0)
            {
                return false;
            }

            offset += n;
        }

        return true;
    }

    private static void PrintLocalAddresses()
    {
        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up || ni.NetworkInterfaceType == NetworkInterfaceType.Loopback)
            {
                continue;
            }

            foreach (var ua in ni.GetIPProperties().UnicastAddresses)
            {
                if (ua.Address.AddressFamily == AddressFamily.InterNetwork)
                {
                    Console.WriteLine($" IPv4    : {ua.Address} ({ni.Name})");
                }
            }
        }
    }

    private sealed class CleanupAction(Action onDispose) : IDisposable
    {
        public void Dispose() => onDispose();
    }
}
