using Duetoo.Core.Features;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class NotificationTests
{
    [Fact]
    public void BuildXml_EscapesUntrustedXmlCharacters()
    {
        var xml = ToastPayloadBuilder.BuildXml("Mail & <App>", "<script>\u0000alert(\"x\")</script>", "Body & 'test'", "https://evil.example/a.png");
        Assert.DoesNotContain("<script>", xml, StringComparison.Ordinal);
        Assert.DoesNotContain("\u0000", xml, StringComparison.Ordinal);
        Assert.DoesNotContain("evil.example", xml, StringComparison.Ordinal);
        Assert.Contains("&lt;script&gt;", xml, StringComparison.Ordinal);
        Assert.Contains("&amp;", xml, StringComparison.Ordinal);
        Assert.Contains("&quot;x&quot;", xml, StringComparison.Ordinal);
    }

    [Fact]
    public void IsValidIconBytes_ChecksMagicHeadersAndSizeCap()
    {
        byte[] png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];
        byte[] jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0];
        byte[] webp = [(byte)'R', (byte)'I', (byte)'F', (byte)'F', 0, 0, 0, 0, (byte)'W', (byte)'E', (byte)'B', (byte)'P'];
        byte[] bad = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];

        Assert.True(ToastPayloadBuilder.IsValidIconBytes(png));
        Assert.True(ToastPayloadBuilder.IsValidIconBytes(jpeg));
        Assert.True(ToastPayloadBuilder.IsValidIconBytes(webp));
        Assert.False(ToastPayloadBuilder.IsValidIconBytes(bad));
        Assert.False(ToastPayloadBuilder.IsValidIconBytes(new byte[ToastPayloadBuilder.MaxIconBytes + 1]));
    }
}
