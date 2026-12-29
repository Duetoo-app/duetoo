using System.Buffers.Binary;
using Duetoo.Core.Protocol;

namespace Duetoo.Core.Control;

public delegate ControlMessage? ControlCapabilityHandler(ControlMessage message);

/// <summary>
/// Pure Spec 029 <c>CTRL</c> dispatcher routing incoming decrypted messages to
/// registered capability handlers (<c>0x0001</c>–<c>0x0040</c>) with automatic
/// <c>PING → PONG</c> replies and clean unsupported-capability errors.
/// </summary>
public sealed class ControlMessageDispatcher
{
    public const ushort ErrUnsupportedCapability = 0x0001;
    private readonly Dictionary<ushort, ControlCapabilityHandler> _handlers = [];

    public void RegisterHandler(ushort capabilityId, ControlCapabilityHandler handler)
    {
        ArgumentNullException.ThrowIfNull(handler);
        _handlers[capabilityId] = handler;
    }

    public bool HasHandler(ushort capabilityId) => _handlers.ContainsKey(capabilityId);

    public ControlMessage? Dispatch(ControlMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);

        if (message.CapabilityId == ProtocolConstants.CapCore && message.MessageType == CoreMessageType.Ping && message.Body.Length == 4)
        {
            var token = BinaryPrimitives.ReadUInt32BigEndian(message.Body);
            var pongBody = new byte[4];
            BinaryPrimitives.WriteUInt32BigEndian(pongBody, token);
            return new ControlMessage(
                ControlFlags.MustUnderstand,
                ProtocolConstants.CapCore,
                CoreMessageType.Pong,
                0,
                pongBody);
        }

        if (_handlers.TryGetValue(message.CapabilityId, out var handler))
        {
            return handler(message);
        }

        if (message.Flags.HasFlag(ControlFlags.MustUnderstand))
        {
            var err = new ControlErrorBody(ErrUnsupportedCapability, message.CapabilityId, message.MessageType, "unsupported");
            return new ControlMessage(
                ControlFlags.None,
                ProtocolConstants.CapCore,
                CoreMessageType.Error,
                message.StreamId,
                err.Encode());
        }

        return null;
    }
}
