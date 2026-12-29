using System.IO;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.Versioning;
using System.Security.Cryptography;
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
    private static readonly TimeSpan HandshakeTimeout = TimeSpan.FromSeconds(30);
    private readonly DotNetCryptoProvider _crypto = new();
    private readonly HostIdentityRecord _identity;
    private readonly DpapiTrustedDeviceStore _trustedStore = new();
    private readonly SemaphoreSlim _pairingPromptGate = new(1, 1);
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
        Console.WriteLine(" Duetoo Windows Host (Live MVP)");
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
            var reader = new BufferedFrameReader(stream);

            try
            {
                using var handshakeCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                handshakeCts.CancelAfter(HandshakeTimeout);
                var hct = handshakeCts.Token;

                var hello = await reader.ReadHelloAsync(hct).ConfigureAwait(false);
                if (hello is null)
                {
                    Console.WriteLine("[conn] Invalid or closed HELLO.");
                    return;
                }

                Console.WriteLine($"[hello] v{hello.Version} {hello.WidthPx}x{hello.HeightPx} @{hello.DensityDpi}dpi");
                if (hello.Version != HandshakeWire.ProtocolVersion)
                {
                    var errCode = hello.Version == 1 ? HandshakeWire.ErrAuthRequired : HandshakeWire.ErrUnsupportedVersion;
                    await stream.WriteAsync(HandshakeWire.EncodeError(errCode), hct).ConfigureAwait(false);
                    return;
                }

                var identFrame = await reader.ReadDautFrameAsync(hct).ConfigureAwait(false);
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

                var trusted = _trustedStore.Find(deviceIdHex);
                SessionCryptoState? sessionCrypto;
                if (trusted is not null && PairingCrypto.ConstantTimeEquals(trusted.PublicKey, ident.DevicePub))
                {
                    Console.WriteLine($"[auth] Trusted device recognized — running fast reconnect.");
                    sessionCrypto = await PerformTrustedReconnectAsync(stream, reader, ident, trusted, hct).ConfigureAwait(false);
                }
                else
                {
                    sessionCrypto = await PerformFirstPairAsync(stream, reader, identFrame.Payload, ident, deviceIdHex, hct).ConfigureAwait(false);
                }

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

                // Wizzo B2: DISPLAY_MODE after CRYPTO_ON must be sealed (EncryptedRecordKind.Control, dautType 0x0C).
                await stream.WriteAsync(DisplayModeFrame.EncodeSealed(sessionCrypto, DisplayMode.Mirror), ct).ConfigureAwait(false);
                Console.WriteLine($"[session] ENCRYPTED + LIVE MIRROR started ({captureWidth}x{captureHeight} @{targetFps}fps, {targetBps / 1_000_000.0:F1} Mbps, {transport}).");

                using var sessionCts = CancellationTokenSource.CreateLinkedTokenSource(ct);
                using var writeGate = new SemaphoreSlim(1, 1);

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
            catch (Exception ex) when (ex is IOException or OperationCanceledException or SocketException or CryptographicException or ArgumentException or InvalidOperationException)
            {
                // Wizzo H2: malformed client payloads never crash the host process.
                Console.WriteLine($"[conn] Closed: {ex.Message}");
            }
        }
    }

    private async Task<SessionCryptoState?> PerformTrustedReconnectAsync(
        NetworkStream stream,
        BufferedFrameReader reader,
        IdentPayload ident,
        TrustedDeviceRecord trusted,
        CancellationToken ct)
    {
        var nonceH = _crypto.RandomBytes(32);
        var hostReauthMsg = PairingCrypto.HostReauthMessage(ident.NonceC, nonceH, ident.DeviceId, _identity.HostId);
        var hostReauthSig = _crypto.Sign(_identity.PrivateKey, hostReauthMsg);
        var challengePayload = AuthFrameWire.EncodeChallenge(_identity.HostId, nonceH, hostReauthSig);
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.Challenge, challengePayload)), ct).ConfigureAwait(false);

        var proofFrame = await reader.ReadDautFrameAsync(ct).ConfigureAwait(false);
        if (proofFrame is null || proofFrame.Type != DautFrameType.Proof || proofFrame.Payload.Length != 64)
        {
            Console.WriteLine("[auth] Expected PROOF frame.");
            return null;
        }

        var devReauthMsg = PairingCrypto.DeviceReauthMessage(ident.NonceC, nonceH, ident.DeviceId, _identity.HostId);
        if (!_crypto.Verify(trusted.PublicKey, devReauthMsg, proofFrame.Payload))
        {
            Console.WriteLine("[auth] Reconnect PROOF signature invalid.");
            return null;
        }

        var ephHPriv = _crypto.GeneratePrivateKey();
        var ephHPub = _crypto.PublicKeyFromPrivate(ephHPriv);
        var keyOfferMsg = PairingCrypto.KeyOfferMessage(ident.NonceC, nonceH, ident.DeviceId, _identity.HostId, ephHPub);
        var keyOfferSig = _crypto.Sign(_identity.PrivateKey, keyOfferMsg);
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.KeyOffer, AuthFrameWire.EncodeKeyOffer(ephHPub, keyOfferSig))), ct).ConfigureAwait(false);

        var keyConfirmFrame = await reader.ReadDautFrameAsync(ct).ConfigureAwait(false);
        if (keyConfirmFrame is null || keyConfirmFrame.Type != DautFrameType.KeyConfirm || keyConfirmFrame.Payload.Length != 65 + 64)
        {
            Console.WriteLine("[auth] Expected KEY_CONFIRM frame.");
            return null;
        }

        var ephC = keyConfirmFrame.Payload[..65];
        var sigC = keyConfirmFrame.Payload[65..];
        var keyConfirmMsg = PairingCrypto.KeyConfirmMessage(ident.NonceC, nonceH, ident.DeviceId, _identity.HostId, ephHPub, ephC);
        if (!_crypto.Verify(trusted.PublicKey, keyConfirmMsg, sigC))
        {
            Console.WriteLine("[auth] KEY_CONFIRM signature invalid.");
            return null;
        }

        var sharedZ = _crypto.SharedSecret(ephHPriv, ephC);
        var kRoot = TransportCrypto.RootFromReconnectEcdh(_crypto, sharedZ, ident.NonceC, nonceH, ident.DeviceId, _identity.HostId);
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.AuthOk, AuthFrameWire.EncodeAuthOk((byte)trusted.Permission, trusted: true))), ct).ConfigureAwait(false);

        var sessionCrypto = new SessionCryptoState(_crypto, _crypto, kRoot, roleIsHost: true);
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.CryptoOn, sessionCrypto.SealConfirm([1, 1]))), ct).ConfigureAwait(false);

        var cryptoOnDevFrame = await reader.ReadDautFrameAsync(ct).ConfigureAwait(false);
        if (cryptoOnDevFrame is null || cryptoOnDevFrame.Type != DautFrameType.CryptoOn)
        {
            Console.WriteLine("[auth] Expected CRYPTO_ON from device.");
            return null;
        }

        _ = sessionCrypto.OpenConfirm(cryptoOnDevFrame.Payload);
        CryptographicOperations.ZeroMemory(ephHPriv);
        CryptographicOperations.ZeroMemory(sharedZ);
        CryptographicOperations.ZeroMemory(kRoot);
        Console.WriteLine($"[auth] Trusted reconnect succeeded for '{trusted.DisplayName}'.");
        return sessionCrypto;
    }

    private async Task<SessionCryptoState?> PerformFirstPairAsync(
        NetworkStream stream,
        BufferedFrameReader reader,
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

        var revealFrame = await reader.ReadDautFrameAsync(ct).ConfigureAwait(false);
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
        await _pairingPromptGate.WaitAsync(ct).ConfigureAwait(false);
        string? line;
        try
        {
            Console.WriteLine($"[PAIR] Device '{ident.Name}' wants to pair.");
            Console.WriteLine($"[PAIR] 6-digit code: >>> {PairingCrypto.FormatSas(sas)} <<<");
            Console.Write("[PAIR] Accept pairing? [y/N]: ");
            line = Console.ReadLine()?.Trim();
        }
        finally
        {
            _pairingPromptGate.Release();
        }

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
        await stream.WriteAsync(AuthFrameWire.Encode(new DautFrame(DautFrameType.CryptoOn, sessionCrypto.SealConfirm([1, 1]))), ct).ConfigureAwait(false);

        var cryptoOnDevFrame = await reader.ReadDautFrameAsync(ct).ConfigureAwait(false);
        if (cryptoOnDevFrame is null || cryptoOnDevFrame.Type != DautFrameType.CryptoOn)
        {
            Console.WriteLine("[auth] Expected CRYPTO_ON from device.");
            return null;
        }

        _ = sessionCrypto.OpenConfirm(cryptoOnDevFrame.Payload);
        CryptographicOperations.ZeroMemory(ephHPriv);
        CryptographicOperations.ZeroMemory(sharedZ);
        CryptographicOperations.ZeroMemory(sessionKey);
        CryptographicOperations.ZeroMemory(kRoot);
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
