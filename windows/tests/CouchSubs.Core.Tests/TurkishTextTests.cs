// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>Ekranda zaten Türkçe olan satır çevrilmez (#289; Mac: TurkishTextTests.swift, Android: TurkishTextTest.kt).</summary>
public class TurkishTextTests
{
    private static readonly Frame Image = Frame.Blank(64, 64);

    [Theory]
    [InlineData("Daha Sonra Güncelle")]
    [InlineData("Sistem Yazillml Güncellem€")] // Yazı tanıma "Yazılımı Güncellemesi"ni bozmuş.
    [InlineData("Lütfen bekleyin.")]
    [InlineData("Ekran görüntüsü kaydedildi")]
    [InlineData("Yardımcı\nolabilir miyim, efendim?")]
    [InlineData("Merchant: Yardımcı olabilir miyim, efendim?")]
    public void TurkishLineIsSure(string text) => Assert.True(TurkishText.IsSure(text));

    [Theory]
    [InlineData("Atatürk said we must defend the city.")]
    [InlineData("Herr Müller wants the system back online.")]
    [InlineData("Play Grand Theft Auto V's Story Mode.")]
    [InlineData("Kurulum sirasmda PS5 sisteminizi kapatmayn.")] // Türkçe harf yok: temkinli, çeviriye gider.
    public void OtherLinesAreNotSure(string text) => Assert.False(TurkishText.IsSure(text));

    /// <summary>
    /// PS5'in Türkçe menüsü (#1443): ortak deneme dosyası turkish-menu.json (Mac/iPhone TurkishTextTests.swift, Android
    /// TurkishTextTest.kt). Harfleri düzleşmiş Türkçe satır Türkçe sayılır, İngilizce satır sayılmaz; çeviri Türkçe harfler
    /// düzleştirilerek aslıyla karşılaştırılır; tek başına okunmuş kısa kırıntı çizilmez.
    /// </summary>
    [Fact]
    public void SharedTurkishMenuCases()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("turkish-menu.json")));
        var root = fixture.RootElement;
        foreach (var text in root.GetProperty("turkish").EnumerateArray().Select(e => e.GetString()!))
            Assert.True(TurkishText.LooksTurkish(text), text);
        foreach (var text in root.GetProperty("english").EnumerateArray().Select(e => e.GetString()!))
            Assert.False(TurkishText.LooksTurkish(text), text);
        foreach (var pair in root.GetProperty("unchanged").EnumerateArray())
            Assert.True(TurkishText.IsUnchanged(pair[0].GetString()!, pair[1].GetString()!), pair[0].GetString());
        foreach (var pair in root.GetProperty("changed").EnumerateArray())
            Assert.False(TurkishText.IsUnchanged(pair[0].GetString()!, pair[1].GetString()!), pair[0].GetString());
        foreach (var text in root.GetProperty("stray").EnumerateArray().Select(e => e.GetString()!))
            Assert.True(StrayWord.IsStray(text), text);
        foreach (var text in root.GetProperty("notStray").EnumerateArray().Select(e => e.GetString()!))
            Assert.False(StrayWord.IsStray(text), text);
    }

    /// <summary>
    /// Konsolun Türkçe arayüzü (#1576): ortak deneme dosyası console-screen.json (Mac/iPhone TurkishTextTests.swift, Android
    /// TurkishTextTest.kt). PS5'in Türkçe ana ekranı, oyun kartı ve ayarlarında Türkçe arayüz satırı en az iki; oyunun
    /// ekranında (PS5'in oyun sırasındaki Türkçe bildirimleriyle de) ve İngilizce ana ekranda ikiden az.
    /// </summary>
    [Fact]
    public void SharedConsoleScreenCases()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("console-screen.json")));
        var root = fixture.RootElement;
        static int Lines(JsonElement screen) => screen.GetProperty("areas").EnumerateArray()
            .Sum(area => TurkishText.ConsoleLines([.. area.EnumerateArray().Select(e => e.GetString()!)]));
        foreach (var screen in root.GetProperty("console").EnumerateArray())
            Assert.True(Lines(screen) >= TurkishText.ConsoleScreenLines, screen.GetProperty("name").GetString());
        foreach (var screen in root.GetProperty("game").EnumerateArray())
            Assert.True(Lines(screen) < TurkishText.ConsoleScreenLines, screen.GetProperty("name").GetString());
    }

    private static async Task Run(SubtitlePipeline pipeline, int frames)
    {
        for (var i = 0; i < frames; i++)
        {
            await pipeline.ProcessAsync(Image, new CropRegion());
            await pipeline.WaitForTranslationsAsync();
        }
    }

    [Fact]
    public async Task TurkishLineIsNotSentToTheEngine()
    {
        var sender = new FakeSender();
        var translator = new FakeTranslator();
        var pipeline = new SubtitlePipeline(new FakeReader("Daha Sonra Güncelle", "Daha Sonra Güncelle", "Daha Sonra Güncelle"), translator, sender);
        await Run(pipeline, 3);
        Assert.Empty(translator.Requested);
        Assert.Empty(sender.Sent);
    }

    [Fact]
    public async Task EnglishLineWithTurkishNameIsTranslated()
    {
        const string line = "Atatürk said no.";
        var sender = new FakeSender();
        var translator = new FakeTranslator();
        var pipeline = new SubtitlePipeline(new FakeReader(line, line, line), translator, sender);
        await Run(pipeline, 3);
        Assert.Equal([line], translator.Requested);
        Assert.Equal(["TR: " + line], sender.Sent);
    }

    [Fact]
    public async Task OtherTargetLanguageTranslatesTurkish()
    {
        var translator = new FakeTranslator();
        var pipeline = new SubtitlePipeline(new FakeReader("Daha Sonra Güncelle", "Daha Sonra Güncelle", "Daha Sonra Güncelle"), translator,
            new FakeSender()) { SkipsTurkish = false };
        await Run(pipeline, 3);
        Assert.Equal(["Daha Sonra Güncelle"], translator.Requested);
    }
}
