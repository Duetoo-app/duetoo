using System.Buffers.Binary;

namespace Duetoo.Core.Input;

public enum PenAction : byte
{
    HoverEnter = 0,
    HoverMove = 1,
    HoverExit = 2,
    Down = 3,
    Move = 4,
    Up = 5,
    Cancel = 6,
}

public enum PenToolType : byte
{
    Pen = 0,
    Eraser = 1,
}

public sealed record PenEvent(
    PenAction Action,
    PenToolType ToolType,
    byte Buttons,
    ushort NormX,
    ushort NormY,
    ushort Pressure,
    sbyte TiltX,
    sbyte TiltY,
    uint TimestampMs)
{
    public const int EncodedSize = 15;
    public const ushort MessageType = 1;
    public bool IsEraser => ToolType == PenToolType.Eraser;
    public bool IsBarrelPressed => (Buttons & 0x01) != 0;

    public byte[] Encode()
    {
        var buf = new byte[EncodedSize];
        buf[0] = (byte)Action;
        buf[1] = (byte)ToolType;
        buf[2] = Buttons;
        BinaryPrimitives.WriteUInt16BigEndian(buf.AsSpan(3), NormX);
        BinaryPrimitives.WriteUInt16BigEndian(buf.AsSpan(5), NormY);
        BinaryPrimitives.WriteUInt16BigEndian(buf.AsSpan(7), Pressure);
        buf[9] = unchecked((byte)TiltX);
        buf[10] = unchecked((byte)TiltY);
        BinaryPrimitives.WriteUInt32BigEndian(buf.AsSpan(11), TimestampMs);
        return buf;
    }

    public static PenEvent? Decode(ReadOnlySpan<byte> body)
    {
        if (body.Length != EncodedSize || body[0] > (byte)PenAction.Cancel || body[1] > (byte)PenToolType.Eraser)
        {
            return null;
        }

        var tiltX = (sbyte)Math.Clamp((int)unchecked((sbyte)body[9]), -90, 90);
        var tiltY = (sbyte)Math.Clamp((int)unchecked((sbyte)body[10]), -90, 90);
        return new PenEvent(
            (PenAction)body[0],
            (PenToolType)body[1],
            body[2],
            BinaryPrimitives.ReadUInt16BigEndian(body[3..5]),
            BinaryPrimitives.ReadUInt16BigEndian(body[5..7]),
            BinaryPrimitives.ReadUInt16BigEndian(body[7..9]),
            tiltX,
            tiltY,
            BinaryPrimitives.ReadUInt32BigEndian(body[11..15]));
    }
}

public sealed record PenConfig(bool Enabled, bool PalmRejection)
{
    public const ushort MessageType = 2;

    public byte[] Encode() => [(byte)(Enabled ? 1 : 0), (byte)(PalmRejection ? 1 : 0)];

    public static PenConfig? Decode(ReadOnlySpan<byte> body) =>
        body.Length == 2 ? new PenConfig(body[0] != 0, body[1] != 0) : null;
}

/// <summary>
/// Enforces Spec 028 D2=A: suppresses finger touch while stylus is hovering/down
/// and for 250 ms after lift.
/// </summary>
public sealed class PalmRejectionGate
{
    public const uint GraceWindowMs = 250;
    private bool _stylusActive;
    private uint? _lastExitMs;

    public void OnPenAction(PenAction action, uint timestampMs)
    {
        switch (action)
        {
            case PenAction.HoverEnter:
            case PenAction.HoverMove:
            case PenAction.Down:
            case PenAction.Move:
                _stylusActive = true;
                _lastExitMs = null;
                break;
            case PenAction.HoverExit:
            case PenAction.Up:
            case PenAction.Cancel:
                _stylusActive = false;
                _lastExitMs = timestampMs;
                break;
        }
    }

    public bool ShouldSuppressFinger(uint timestampMs)
    {
        if (_stylusActive)
        {
            return true;
        }

        // Unchecked subtraction handles uint32 wraparound cleanly.
        if (_lastExitMs is uint exitMs && unchecked(timestampMs - exitMs) < GraceWindowMs)
        {
            return true;
        }

        return false;
    }
}
