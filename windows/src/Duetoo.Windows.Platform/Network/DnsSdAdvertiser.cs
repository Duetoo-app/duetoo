using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using Duetoo.Core.Protocol;

namespace Duetoo.Windows.Platform.Network;

/// <summary>
/// Advertises <c>_duetoo._tcp.local</c> via Windows 10/11 native DNS-SD
/// (<c>dnsapi.dll</c> <c>DnsServiceRegister</c>) with zero Bonjour dependency.
/// </summary>
[SupportedOSPlatform("windows10.0.19041.0")]
public sealed class DnsSdAdvertiser : IDisposable
{
    private const int DnsRequestPending = 9506;
    private DnsServiceCancel _cancel;
    private bool _registered;

    public bool IsRegistered => _registered;

    public int Register(string displayName, string hostIdHex, ushort port = ProtocolConstants.DefaultTcpPort)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(displayName);
        ArgumentException.ThrowIfNullOrWhiteSpace(hostIdHex);

        var instanceName = $"{displayName}.{ProtocolConstants.MdnsServiceType}";
        var hostTarget = $"{Environment.MachineName}.local";
        var keys = new[]
        {
            ProtocolConstants.TxtKeyDisplayName,
            ProtocolConstants.TxtKeyHostId,
            ProtocolConstants.TxtKeyVersion,
        };
        var values = new[]
        {
            displayName,
            hostIdHex,
            ProtocolConstants.ProtocolVersion.ToString(System.Globalization.CultureInfo.InvariantCulture),
        };

        var keyPtrs = keys.Select(Marshal.StringToHGlobalUni).ToArray();
        var valPtrs = values.Select(Marshal.StringToHGlobalUni).ToArray();
        var keysHandle = GCHandle.Alloc(keyPtrs, GCHandleType.Pinned);
        var valsHandle = GCHandle.Alloc(valPtrs, GCHandleType.Pinned);
        var servicePtr = IntPtr.Zero;

        try
        {
            var instance = new DnsServiceInstance
            {
                ServiceName = instanceName,
                HostName = hostTarget,
                Port = port,
                TxtCount = (uint)keys.Length,
                Keys = keysHandle.AddrOfPinnedObject(),
                Values = valsHandle.AddrOfPinnedObject(),
            };
            servicePtr = Marshal.AllocHGlobal(Marshal.SizeOf<DnsServiceInstance>());
            Marshal.StructureToPtr(instance, servicePtr, false);

            var request = new DnsServiceRegisterRequest
            {
                Version = 1,
                InterfaceIndex = 0,
                ServiceInstance = servicePtr,
                RegisterCompletionCallback = IntPtr.Zero,
                QueryContext = IntPtr.Zero,
                Credentials = IntPtr.Zero,
                UnicastEnabled = 0,
            };

            var status = DnsServiceRegister(ref request, ref _cancel);
            _registered = status == 0 || status == DnsRequestPending;
            return status;
        }
        finally
        {
            if (servicePtr != IntPtr.Zero)
            {
                Marshal.FreeHGlobal(servicePtr);
            }

            keysHandle.Free();
            valsHandle.Free();
            foreach (var p in keyPtrs)
            {
                Marshal.FreeHGlobal(p);
            }

            foreach (var p in valPtrs)
            {
                Marshal.FreeHGlobal(p);
            }
        }
    }

    public void Dispose()
    {
        if (_registered)
        {
            var request = new DnsServiceRegisterRequest { Version = 1 };
            _ = DnsServiceDeRegister(ref request, ref _cancel);
            _registered = false;
        }
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct DnsServiceInstance
    {
        public string ServiceName;
        public string HostName;
        public IntPtr Ip4Address;
        public IntPtr Ip6Address;
        public ushort Port;
        public ushort Priority;
        public ushort Weight;
        public uint TxtCount;
        public IntPtr Keys;
        public IntPtr Values;
        public uint InterfaceIndex;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DnsServiceCancel
    {
        public IntPtr Reserved;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DnsServiceRegisterRequest
    {
        public uint Version;
        public uint InterfaceIndex;
        public IntPtr ServiceInstance;
        public IntPtr RegisterCompletionCallback;
        public IntPtr QueryContext;
        public IntPtr Credentials;
        public int UnicastEnabled;
    }

    [DllImport("dnsapi.dll", EntryPoint = "DnsServiceRegister", CharSet = CharSet.Unicode)]
    private static extern int DnsServiceRegister(ref DnsServiceRegisterRequest request, ref DnsServiceCancel cancel);

    [DllImport("dnsapi.dll", EntryPoint = "DnsServiceDeRegister", CharSet = CharSet.Unicode)]
    private static extern int DnsServiceDeRegister(ref DnsServiceRegisterRequest request, ref DnsServiceCancel cancel);
}
