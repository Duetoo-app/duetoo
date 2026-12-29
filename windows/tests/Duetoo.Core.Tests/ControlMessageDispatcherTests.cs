using Duetoo.Core.Control;
using Duetoo.Core.Protocol;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class ControlMessageDispatcherTests
{
    [Fact]
    public void Dispatch_RepliesPongToCorePing()
    {
        var dispatcher = new ControlMessageDispatcher();
        var ping = new ControlMessage(ControlFlags.MustUnderstand, ProtocolConstants.CapCore, CoreMessageType.Ping, 0, [0, 0, 0, 42]);
        var reply = dispatcher.Dispatch(ping);
        Assert.NotNull(reply);
        Assert.Equal(ProtocolConstants.CapCore, reply.CapabilityId);
        Assert.Equal(CoreMessageType.Pong, reply.MessageType);
        Assert.Equal(new byte[] { 0, 0, 0, 42 }, reply.Body);
    }

    [Fact]
    public void Dispatch_RoutesToRegisteredHandlerAndErrorsWhenMustUnderstandMissing()
    {
        var dispatcher = new ControlMessageDispatcher();
        var called = false;
        dispatcher.RegisterHandler(ProtocolConstants.CapPenStylus, _ =>
        {
            called = true;
            return null;
        });

        Assert.Null(dispatcher.Dispatch(new ControlMessage(ControlFlags.None, ProtocolConstants.CapPenStylus, 1, 0, [])));
        Assert.True(called);

        var err = dispatcher.Dispatch(new ControlMessage(ControlFlags.MustUnderstand, ProtocolConstants.CapClipboard, 1, 3, []));
        Assert.NotNull(err);
        Assert.Equal(CoreMessageType.Error, err.MessageType);
        Assert.Equal(3u, err.StreamId);
    }
}
