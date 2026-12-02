// SPDX-License-Identifier: AGPL-3.0-only

using System.Xml.Linq;

namespace CouchSubs.Shell.Tests;

/// <summary>
/// Sadeleştirilmiş Ayarlar (Windows): eski bölümlere giden her bağlantı (eski sayfa sırası 0–8, Mac bölüm adları) yeni yerine
/// gider; SettingsView'daki sekmeler SettingsDestination sırasındadır ve gezinmede beş ana bölüm vardır.
/// </summary>
public class SettingsDestinationTests
{
    private static readonly XNamespace Xaml = "http://schemas.microsoft.com/winfx/2006/xaml";

    [Theory]
    [InlineData(0, SettingsDestination.Translation)]   // Temel
    [InlineData(1, SettingsDestination.Subtitles)]     // Altyazı Görünümü
    [InlineData(2, SettingsDestination.Advanced)]      // Gelişmiş
    [InlineData(3, SettingsDestination.Reading)]       // Altyazı Alanı
    [InlineData(4, SettingsDestination.Packs)]         // Oyun Paketleri
    [InlineData(5, SettingsDestination.Dubbing)]       // Türkçe Seslendirme
    [InlineData(6, SettingsDestination.Subtitles)]     // Çıkış Ekranları
    [InlineData(7, SettingsDestination.Shortcuts)]     // Klavye Kısayolları
    [InlineData(8, SettingsDestination.Devices)]       // Konsol ve Kaynak
    public void EveryLegacyPageOpensItsNewPlace(int legacy, SettingsDestination expected)
    {
        Assert.Equal(expected, SettingsDestinations.OfLegacyPage(legacy));
        // Gezinmede seçili görünen bölüm, eski bölümün yeni bölümüdür (SettingsChoices eşlemesi).
        var group = SettingsChoices.GroupOfLegacyPage(legacy)!.Value;
        Assert.Equal(SettingsDestinations.Of(group).Parent(), expected.Parent());
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(9)]
    public void UnknownLegacyPageOpensNothing(int legacy) => Assert.Null(SettingsDestinations.OfLegacyPage(legacy));

    [Fact]
    public void LegacySectionNamesIgnoreCase()
    {
        Assert.Equal(SettingsDestination.Packs, SettingsDestinations.OfLegacySection("PACKS"));
        Assert.Equal(SettingsDestination.Reading, SettingsDestinations.OfLegacySection("area"));
        Assert.Null(SettingsDestinations.OfLegacySection("profile"));
    }

    [Fact]
    public void SubpagesBelongToTheirSection()
    {
        Assert.Equal(SettingsDestination.App, SettingsDestination.Advanced.Parent());
        Assert.Equal(SettingsDestination.Translation, SettingsDestination.Packs.Parent());
        Assert.Equal(SettingsDestination.Translation, SettingsDestination.Dubbing.Parent());
        Assert.Equal(SettingsDestination.Reading, SettingsDestination.ExtraAreas.Parent());
        Assert.Equal(SettingsDestination.Reading, SettingsDestination.GameProfiles.Parent());
        Assert.Equal(SettingsDestination.Reading, SettingsDestination.Shortcuts.Parent());
        foreach (var group in SettingsChoices.MainGroups)
            Assert.False(SettingsDestinations.Of(group).IsSubpage());
    }

    private static XDocument SettingsXaml()
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
        {
            var file = Path.Combine(dir.FullName, "windows", "src", "CouchSubs.App", "Views", "SettingsView.xaml");
            if (File.Exists(file)) return XDocument.Load(file);
        }
        throw new FileNotFoundException("SettingsView.xaml bulunamadı");
    }

    /// Sekmeler SettingsDestination sırasında ("TranslationPage", "SubtitlesPage" …): SettingsView sekmeyi sayıyla açar.
    [Fact]
    public void SettingsTabsFollowTheDestinationOrder()
    {
        var tabs = SettingsXaml().Descendants().Where(e => e.Name.LocalName == "TabItem")
            .Select(e => (string?)e.Attribute(Xaml + "Name")).ToList();
        Assert.Equal(Enum.GetNames<SettingsDestination>().Select(name => name + "Page").ToList(), tabs);
    }

    /// Gezinmede yalnız beş ana bölüm (Çeviri, Altyazı, Okuma, Cihazlar, Uygulama), sırası ve Tag'i sekme sırası.
    [Fact]
    public void NavigationShowsTheFiveSections()
    {
        var items = SettingsXaml().Descendants().Where(e => e.Name.LocalName == "NavItem").Select(e => (string?)e.Attribute("Tag")).ToList();
        // Fork: beş ana bölüm sırasıyla; ayrıca Oyun Görüntüsü (SettingsDestination.GamePicture) kendi satırında.
        var fork = ((int)SettingsDestination.GamePicture).ToString();
        Assert.Contains(fork, items);
        Assert.Equal(SettingsChoices.MainGroups.Select(g => ((int)SettingsDestinations.Of(g)).ToString()).ToList(), items.Where(t => t != fork).ToList());
    }
}
