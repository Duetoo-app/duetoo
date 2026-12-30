using Duetoo.Core.Features;
using Xunit;

namespace Duetoo.Core.Tests;

public sealed class ReverseCastTests
{
    [Fact]
    public void LetterboxMapper_IgnoresBlackBarsAndMapsCenterAccurately()
    {
        // Portrait 1080x2400 video inside 1000x1000 square viewer -> horizontal letterbox bars.
        Assert.False(LetterboxMapper.TryMapToNormalized(10, 500, 1000, 1000, 1080, 2400, out _, out _));
        Assert.True(LetterboxMapper.TryMapToNormalized(500, 500, 1000, 1000, 1080, 2400, out var nx, out var ny));
        Assert.Equal(0.5, nx, 3);
        Assert.Equal(0.5, ny, 3);
    }
}
