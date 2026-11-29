// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;

namespace CouchSubs.Core.Tests;

/// Konsol Xbox seçiliyken ana ekran metinleri "PS5" demez; PS5 seçiliyken metinler değişmez (#1470). Türkçe ve İngilizce.
public class ConsoleTextTests
{
    public static TheoryData<string> Languages => ["tr", "en"];

    [Theory]
    [MemberData(nameof(Languages))]
    public void XboxTextsNameTheXbox(string language)
    {
        var text = Localizer.ForLanguage(language);
        foreach (var pick in new Func<bool, string>[]
                 {
                     xbox => ConsoleText.PictureStoppedTitle(text, xbox, 12),
                     xbox => ConsoleText.PictureStoppedMessage(text, xbox),
                     xbox => ConsoleText.ScreenNoPicture(text, xbox),
                 })
        {
            Assert.Contains("Xbox", pick(true));
            Assert.DoesNotContain("PS5", pick(true));
            Assert.Contains("PS5", pick(false));
            Assert.DoesNotContain("Xbox", pick(false));
        }
    }

    [Fact]
    public void TurkishXboxTextsComeFromCatalog()
    {
        var tr = Localizer.ForLanguage("tr");
        Assert.Equal("Xbox görüntüsü 12 saniyedir gelmiyor.", ConsoleText.PictureStoppedTitle(tr, true, 12));
        Assert.Equal("PS5 görüntüsü 12 saniyedir gelmiyor.", ConsoleText.PictureStoppedTitle(tr, false, 12));
        Assert.Equal("Ekran yakalanamadı: Xbox'tan henüz görüntü gelmedi.", ConsoleText.ScreenNoPicture(tr, true));
        Assert.Equal("Xbox'ta oyunu aç, sonra başlat.", tr["Open the game on the Xbox, then start."]);
    }
}
