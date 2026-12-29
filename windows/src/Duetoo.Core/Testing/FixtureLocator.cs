using System.Text.Json;

namespace Duetoo.Core.Testing;

/// <summary>
/// Locates and loads shared cross-platform JSON fixtures under <c>protocol/fixtures/</c>.
/// </summary>
public static class FixtureLocator
{
    public const string RelativeFixturesPath = "protocol/fixtures";

    public static string FindFixturesDirectory(string? startDirectory = null)
    {
        var current = new DirectoryInfo(startDirectory ?? AppContext.BaseDirectory);
        while (current is not null)
        {
            var candidate = Path.Combine(current.FullName, "protocol", "fixtures");
            if (Directory.Exists(candidate))
            {
                return candidate;
            }

            current = current.Parent;
        }

        throw new DirectoryNotFoundException(
            $"Could not locate '{RelativeFixturesPath}' walking upward from '{startDirectory ?? AppContext.BaseDirectory}'.");
    }

    public static string ReadFixtureText(string fileName, string? fixturesDirectory = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(fileName);
        var dir = fixturesDirectory ?? FindFixturesDirectory();
        var fullPath = Path.Combine(dir, fileName);
        if (!File.Exists(fullPath))
        {
            throw new FileNotFoundException($"Shared protocol fixture not found: '{fileName}'.", fullPath);
        }

        return File.ReadAllText(fullPath);
    }

    public static JsonDocument LoadFixtureJson(string fileName, string? fixturesDirectory = null)
    {
        var json = ReadFixtureText(fileName, fixturesDirectory);
        return JsonDocument.Parse(json);
    }
}
