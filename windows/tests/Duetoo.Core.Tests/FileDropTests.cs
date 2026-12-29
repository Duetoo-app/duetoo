using Duetoo.Core.Features;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class FileDropTests
{
    [Theory]
    [InlineData("..\\..\\evil.exe", "evil.exe")]
    [InlineData("/etc/passwd", "passwd")]
    [InlineData("CON.txt", "_CON.txt")]
    [InlineData("CON.tar.gz", "_CON.tar.gz")]
    [InlineData("CON .txt", "_CON .txt")]
    [InlineData("nul", "_nul")]
    [InlineData("a<b>c:d\"e|f?g*.png", "a_b_c_d_e_f_g_.png")]
    [InlineData("trailing. ", "trailing")]
    [InlineData("   ", "file")]
    public void SanitizeFileName_EnforcesWindowsSafety(string input, string expected) =>
        Assert.Equal(expected, WindowsFileSanitizer.SanitizeFileName(input));

    [Fact]
    public void ResolveUniquePath_AppendsSuffixWhenFileExists()
    {
        var dir = Path.Combine(Path.GetTempPath(), $"duetoo-fd-{Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        try
        {
            var first = Path.Combine(dir, "photo.png");
            File.WriteAllText(first, "1");
            var second = WindowsFileSanitizer.ResolveUniquePath(dir, "photo.png");
            Assert.Equal(Path.Combine(dir, "photo (1).png"), second);
        }
        finally
        {
            Directory.Delete(dir, recursive: true);
        }
    }
}
