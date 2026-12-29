using Duetoo.Core.Protocol;

namespace Duetoo.Core.Features;

public enum CameraLens
{
    Back,
    Front,
}

public enum WebcamOutputMode
{
    PreviewOnly,
    VirtualCameraWin11,
}

/// <summary>
/// Session controller for <c>0x0033 WEBCAM_MIC</c> (Spec 042):
/// exposes "Duetoo Camera" via <c>IMFVirtualCamera</c> on Windows 11 with preview-only
/// fallback on Windows 10.
/// </summary>
public sealed class WebcamSessionController
{
    public const ushort CapabilityId = ProtocolConstants.CapWebcamMic;
    public const string VirtualCameraName = "Duetoo Camera";

    public bool IsStreaming { get; private set; }
    public CameraLens ActiveLens { get; private set; } = CameraLens.Back;
    public WebcamOutputMode OutputMode { get; }

    public WebcamSessionController(bool supportsVirtualCamera)
    {
        OutputMode = supportsVirtualCamera ? WebcamOutputMode.VirtualCameraWin11 : WebcamOutputMode.PreviewOnly;
    }

    public void Start(CameraLens lens = CameraLens.Back)
    {
        ActiveLens = lens;
        IsStreaming = true;
    }

    public CameraLens ToggleLens()
    {
        ActiveLens = ActiveLens == CameraLens.Back ? CameraLens.Front : CameraLens.Back;
        return ActiveLens;
    }

    public void Stop() => IsStreaming = false;
}
