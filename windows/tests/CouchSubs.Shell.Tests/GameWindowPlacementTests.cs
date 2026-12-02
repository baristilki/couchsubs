// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;
using Region = (string Text, CouchSubs.Core.TextBox? Box, System.Collections.Generic.IReadOnlyList<CouchSubs.Core.ScreenTranslation.Item>? Blocks);

namespace CouchSubs.Shell.Tests;

/// <summary>
/// #1479, #1616: görüntü bir pencereden okunurken yerinde çevrilen öğeler o pencerenin üstünde, kendi yerinde çizilir.
/// Kaynak karedeki 0…1 koordinat → ekran pikseli, DPI, pencere taşıma/küçültme ve öğelerin katman ile altyazı penceresi
/// arasında ayrımı (Mac: GameWindowPlacementTests).
/// </summary>
public class GameWindowPlacementTests
{
    /// <summary>chiaki-ng penceresi: başlık çubuklu, 1600x900 iç alan, görünen sınır 1602x932.</summary>
    private static readonly PixelRect Visual = new(100, 50, 1702, 982);
    /// <summary>GetWindowRect görünmez boyutlandırma kenarlarını da sayar (her yanda 7 piksel, üstte yok).</summary>
    private static readonly PixelRect WindowRect = new(93, 50, 1709, 989);

    private static GameWindowProbe Probe(int frameWidth, int frameHeight, PixelRect? visual = null, PixelRect? window = null,
        bool minimized = false, bool cloaked = false, bool exists = true, bool visible = true) =>
        new(exists, visible, minimized, cloaked, visual ?? Visual, window ?? WindowRect, frameWidth, frameHeight);

    [Fact]
    public void AppliesOnlyWithTheSettingTheComputerScreenAndAWindowSource()
    {
        Assert.True(GameWindowPlacement.Applies(enabled: true, showsOnComputer: true, readsWindow: true, running: true));
        Assert.False(GameWindowPlacement.Applies(enabled: false, showsOnComputer: true, readsWindow: true, running: true));
        // Altyazı yalnız TV'de ya da OBS'de: saydam pencere yok, hiçbir şey değişmez.
        Assert.False(GameWindowPlacement.Applies(enabled: true, showsOnComputer: false, readsWindow: true, running: true));
        // Görüntü PS5/Xbox bağlantısından: bilgisayar ekranında oyun penceresi yok.
        Assert.False(GameWindowPlacement.Applies(enabled: true, showsOnComputer: true, readsWindow: false, running: true));
        Assert.False(GameWindowPlacement.Applies(enabled: true, showsOnComputer: true, readsWindow: true, running: false));
    }

    [Fact]
    public void WindowsGraphicsCaptureFrameMapsToTheVisibleWindowBounds()
    {
        // Windows.Graphics.Capture kareyi görünen sınır boyunda verir (1602x932).
        Assert.Equal(Visual, GameWindowPlacement.Area(Probe(1602, 932)));
    }

    [Fact]
    public void PrintWindowFrameMapsToTheWindowRect()
    {
        // Yedek yol (PrintWindow) GetWindowRect boyunda çizer (görünmez kenarlarla): karenin oranına uyan aday seçilir.
        var visual = new PixelRect(0, 0, 1280, 720);
        var window = new PixelRect(-8, 0, 1288, 1000);
        Assert.Equal(window, GameWindowPlacement.Area(Probe(1296, 1000, visual, window)));
    }

    [Fact]
    public void FullScreenChiakiMapsToTheWholeScreen()
    {
        var screen = new PixelRect(0, 0, 1920, 1080);
        Assert.Equal(screen, GameWindowPlacement.Area(Probe(1920, 1080, screen, screen)));
    }

    [Fact]
    public void MinimizedHiddenCloakedOrClosedWindowHidesTheLayer()
    {
        Assert.Null(GameWindowPlacement.Area(Probe(1602, 932, minimized: true)));
        Assert.Null(GameWindowPlacement.Area(Probe(1602, 932, cloaked: true)));
        Assert.Null(GameWindowPlacement.Area(Probe(1602, 932, visible: false)));
        Assert.Null(GameWindowPlacement.Area(Probe(1602, 932, exists: false)));
    }

    [Fact]
    public void ResizedWindowWaitsForTheFrameOfTheNewSize()
    {
        // Pencere 4:3'e daraltıldı, okuma henüz eski (16:9) kareyi veriyor: katman o an çizilmez (öğeler yanlış yere düşmesin).
        var narrow = new PixelRect(100, 50, 1060, 770);
        Assert.Null(GameWindowPlacement.Area(Probe(1602, 932, narrow, narrow)));
        // Aynı oranda büyütmede kare boyu farklı olsa da oranlar aynı: katman yeni yerde.
        var bigger = new PixelRect(0, 0, 1920, 1080);
        Assert.Equal(bigger, GameWindowPlacement.Area(Probe(1280, 720, bigger, bigger)));
    }

    [Fact]
    public void MovedWindowCarriesTheLayerAndThePhoneBubble()
    {
        var bubble = new TextBox(0.70, 0.40, 0.90, 0.46);
        var before = GameWindowPlacement.ToScreen(bubble, GameWindowPlacement.Area(Probe(1602, 932))!.Value);
        // Pencere 300 piksel sağa, 40 piksel aşağı taşındı.
        var moved = new PixelRect(Visual.Left + 300, Visual.Top + 40, Visual.Right + 300, Visual.Bottom + 40);
        var after = GameWindowPlacement.ToScreen(bubble, GameWindowPlacement.Area(Probe(1602, 932, moved, moved))!.Value);
        Assert.Equal(before.Left + 300, after.Left);
        Assert.Equal(before.Top + 40, after.Top);
        Assert.Equal(before.Width, after.Width);
        Assert.Equal(before.Height, after.Height);
    }

    [Fact]
    public void FramePointMapsToTheScreenPixelInsideTheWindow()
    {
        // Karenin ortası pencerenin ortası; telefonun sağ üst köşesi aynı oranla.
        Assert.Equal((901.0, 516.0), GameWindowPlacement.ToScreen(0.5, 0.5, Visual));
        var phone = GameWindowPlacement.ToScreen(new TextBox(0.75, 0.2, 0.95, 0.8), Visual);
        Assert.Equal(new PixelRect(1302, 236, 1622, 796), phone);
    }

    [Fact]
    public void SecondMonitorOnTheLeftHasNegativeCoordinates()
    {
        var left = new PixelRect(-2560, 0, 0, 1440);
        Assert.Equal(left, GameWindowPlacement.Area(Probe(2560, 1440, left, left)));
        Assert.Equal((-1280.0, 720.0), GameWindowPlacement.ToScreen(0.5, 0.5, left));
    }

    [Fact]
    public void PixelsBecomeWpfUnitsByTheScreenDpi()
    {
        // %150 ölçekli ekranda (144 DPI) 1920x1080 piksel 1280x720 WPF birimidir; %100'de aynı kalır.
        var area = new PixelRect(1920, 0, 3840, 1080);
        Assert.Equal(new ScreenArea(1280, 0, 1280, 720), GameWindowPlacement.ToDips(area, 144));
        Assert.Equal(new ScreenArea(1920, 0, 1920, 1080), GameWindowPlacement.ToDips(area, 96));
        Assert.Equal(new ScreenArea(1920, 0, 1920, 1080), GameWindowPlacement.ToDips(area, double.NaN));
    }

    private static ScreenTranslation.Item Styled(string text, double top) =>
        new(text, "TR " + text, new TextBox(0.1, top, 0.4, top + 0.04), 0.03) { Look = new TextLook(false, false, "left", false, false) };

    private static ScreenTranslation.Item Plain(string text, double top) => new(text, "TR " + text, new TextBox(0.1, top, 0.4, top + 0.04), 0.03);

    [Fact]
    public void PhoneAndStyledBlocksGoToTheLayerPlainBoxesStayInTheSubtitleWindow()
    {
        var phone = new List<ScreenTranslation.Item> { Plain("Where are you?", 0.3) };
        var regions = new Dictionary<string, Region>
        {
            [GameWindowItems.PhoneId] = ("Neredesin?", new TextBox(0.7, 0.2, 0.95, 0.8), phone),
            ["preset-help"] = ("Yardım", new TextBox(0.02, 0.05, 0.3, 0.2), [Styled("Press X to jump", 0.05)]),
            ["user-1"] = ("Kullanıcının alanı", new TextBox(0.4, 0.9, 0.6, 0.95), null),
        };
        var auto = new Dictionary<string, Region>
        {
            ["auto-map"] = ("Harita", new TextBox(0.5, 0.5, 0.7, 0.6), [Styled("Vice Beach", 0.5)]),
        };
        var parts = GameWindowItems.Split(regions, auto);
        Assert.Same(phone, parts.Phone);
        Assert.Equal(new[] { "TR Press X to jump", "TR Vice Beach" }, parts.InPlace.Select(i => i.Translation).Order());
        // Altyazı penceresinde yalnız stili bilinmeyen kullanıcı alanı kalır; telefon ve otomatik ekran yazısı orada çizilmez.
        Assert.Equal(new[] { "user-1" }, parts.Listed.Keys);
    }

    [Fact]
    public void AutoScreenTextNeverReachesTheSubtitleWindow()
    {
        var auto = new Dictionary<string, Region> { ["auto-1"] = ("x", null, [Plain("Unknown style", 0.2)]) };
        var parts = GameWindowItems.Split(new Dictionary<string, Region>(), auto);
        Assert.Empty(parts.Listed);
        Assert.Empty(parts.InPlace);
    }
}
