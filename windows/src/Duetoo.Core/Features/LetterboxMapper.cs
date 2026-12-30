using Duetoo.Core.Protocol;

namespace Duetoo.Core.Features;

public enum ReverseCastControlState
{
    ViewOnly,
    ControlActive,
}

/// <summary>
/// Maps clicks inside a letterboxed Reverse Cast viewer window onto normalized Android
/// coordinates (<c>0..1</c>), ignoring black letterbox bars (Spec 040).
/// </summary>
public static class LetterboxMapper
{
    public const ushort CastCapabilityId = ProtocolConstants.CapReverseCast;
    public const ushort InputCapabilityId = ProtocolConstants.CapReverseCastInput;

    public static bool TryMapToNormalized(
        double clickX,
        double clickY,
        double viewWidth,
        double viewHeight,
        double videoWidth,
        double videoHeight,
        out double normX,
        out double normY)
    {
        normX = 0;
        normY = 0;
        if (!double.IsFinite(clickX) || !double.IsFinite(clickY)
            || !double.IsFinite(viewWidth) || !double.IsFinite(viewHeight)
            || !double.IsFinite(videoWidth) || !double.IsFinite(videoHeight)
            || viewWidth <= 0 || viewHeight <= 0 || videoWidth <= 0 || videoHeight <= 0)
        {
            return false;
        }

        var viewAspect = viewWidth / viewHeight;
        var videoAspect = videoWidth / videoHeight;
        double renderW, renderH, offsetX, offsetY;
        if (videoAspect > viewAspect)
        {
            renderW = viewWidth;
            renderH = viewWidth / videoAspect;
            offsetX = 0;
            offsetY = (viewHeight - renderH) / 2.0;
        }
        else
        {
            renderH = viewHeight;
            renderW = viewHeight * videoAspect;
            offsetX = (viewWidth - renderW) / 2.0;
            offsetY = 0;
        }

        if (clickX < offsetX || clickX > offsetX + renderW || clickY < offsetY || clickY > offsetY + renderH)
        {
            return false;
        }

        normX = Math.Clamp((clickX - offsetX) / renderW, 0.0, 1.0);
        normY = Math.Clamp((clickY - offsetY) / renderH, 0.0, 1.0);
        return true;
    }
}
