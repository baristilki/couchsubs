// SPDX-License-Identifier: AGPL-3.0-only

namespace CouchSubs.Shell.Tests;

/// <summary>#1511: tam ekran chiaki-ng penceresine eklenen kenarlık (#1232) ekranın dört kenarında beyaz çizgi olarak görünmüyor.</summary>
public class ChiakiBorderGeometryTests
{
    private static readonly PixelRect Screen = new(0, 0, 1920, 1080);
    private static readonly FrameInsets ThinBorder = new(1, 1, 1, 1);

    private static PixelRect ClientOf(PixelRect window, FrameInsets frame) =>
        new(window.Left + frame.Left, window.Top + frame.Top, window.Right - frame.Right, window.Bottom - frame.Bottom);

    [Fact]
    public void BorderAtScreenSizeShowsALineOnEveryEdge()
    {
        // #1232'nin bıraktığı durum: pencere ekran boyunda, 1 piksellik çerçeve ekranın içinde.
        var client = ClientOf(Screen, ThinBorder);
        Assert.False(ChiakiBorderGeometry.HidesFrame(Screen, client));
    }

    [Fact]
    public void CoveringWindowPushesTheBorderOffScreenOnAllFourSides()
    {
        var window = ChiakiBorderGeometry.Covering(Screen, ThinBorder);
        var client = ClientOf(window, ThinBorder);
        Assert.True(ChiakiBorderGeometry.HidesFrame(Screen, client));
        Assert.Equal(Screen.Left, client.Left);
        Assert.Equal(Screen.Top, client.Top);
        Assert.Equal(Screen.Right, client.Right);
    }

    [Fact]
    public void ClientIsNeverExactlyScreenSizedSoSubtitlesStayOnTop()
    {
        // İç alan ekranla birebir aynı olursa Windows pencereyi yeniden tam ekran sayıp altyazıyı örtebilir (#1232).
        var window = ChiakiBorderGeometry.Covering(Screen, ThinBorder);
        var client = ClientOf(window, ThinBorder);
        Assert.NotEqual(Screen, client);
        Assert.Equal(Screen.Height + 1, client.Height);
        Assert.Equal(Screen.Width, client.Width);
    }

    [Fact]
    public void WorksOnASecondMonitorWithThickerFrame()
    {
        var monitor = new PixelRect(-2560, -200, 0, 1240);
        var frame = new FrameInsets(2, 2, 2, 2);
        var window = ChiakiBorderGeometry.Covering(monitor, frame);
        Assert.Equal(new PixelRect(-2562, -202, 2, 1243), window);
        Assert.True(ChiakiBorderGeometry.HidesFrame(monitor, ClientOf(window, frame)));
    }

    [Fact]
    public void NoFrameLeavesTheWindowAsIs()
    {
        Assert.Equal(Screen, ChiakiBorderGeometry.Covering(Screen, new FrameInsets(0, 0, 0, 0)));
    }

    [Fact]
    public void InsetsAreMeasuredFromWindowAndClient()
    {
        var insets = ChiakiBorderGeometry.Insets(Screen, new PixelRect(1, 1, 1919, 1079));
        Assert.Equal(ThinBorder, insets);
    }
}
