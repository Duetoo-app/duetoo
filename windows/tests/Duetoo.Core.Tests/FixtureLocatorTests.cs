using Duetoo.Core.Testing;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class FixtureLocatorTests
{
    [Fact]
    public void FindFixturesDirectory_FindsSharedProtocolFixtures()
    {
        var dir = FixtureLocator.FindFixturesDirectory();
        Assert.True(Directory.Exists(dir));
        Assert.True(File.Exists(Path.Combine(dir, "control-v1.json")));
    }

    [Fact]
    public void ReadFixtureText_MissingFile_ThrowsFileNotFoundException()
    {
        var dir = FixtureLocator.FindFixturesDirectory();
        Assert.Throws<FileNotFoundException>(() =>
            FixtureLocator.ReadFixtureText("does-not-exist-fixture.json", dir));
    }

    [Fact]
    public void FindFixturesDirectory_InvalidRoot_ThrowsDirectoryNotFoundException()
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"duetoo-test-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        try
        {
            Assert.Throws<DirectoryNotFoundException>(() =>
                FixtureLocator.FindFixturesDirectory(tempDir));
        }
        finally
        {
            Directory.Delete(tempDir, recursive: true);
        }
    }
}
