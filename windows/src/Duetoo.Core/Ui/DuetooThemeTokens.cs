namespace Duetoo.Core.Ui;

/// <summary>
/// Exact Duetoo brand tokens matching macOS <c>BrandTheme.swift</c> and Android <c>colors.xml</c>
/// (Copper + Ink + Cream identity).
/// </summary>
public static class DuetooThemeTokens
{
    public const string InkHex = "#101114";
    public const string CanvasSurfaceHex = "#131519";
    public const string CardSurfaceHex = "#17191E";
    public const string InkRaisedHex = "#1C1F27";
    public const string InkLineHex = "#343846";
    public const string CreamHex = "#F4F1EA";
    public const string MutedHex = "#A8A59C";
    public const string CopperHex = "#E7A15A";
    public const string OnCopperHex = "#1A1208";
    public const string BronzeHex = "#D4843E";
    public const string SandHex = "#F0C88C";
    public const string EmeraldHex = "#34D399";

    // Backward-compatible aliases
    public const string BackgroundHex = InkHex;
    public const string SidebarHex = CanvasSurfaceHex;
    public const string CardHex = CardSurfaceHex;
    public const string BorderHex = InkLineHex;
    public const string AccentHex = CopperHex;
    public const string SuccessHex = EmeraldHex;
    public const string WarningHex = SandHex;
    public const string TextPrimaryHex = CreamHex;
    public const string TextSecondaryHex = MutedHex;
}
