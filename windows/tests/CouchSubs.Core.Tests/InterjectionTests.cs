// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Yalnız ünlemden oluşan satır motora gitmez, aslı gösterilir (#1576; Mac/iPhone InterjectionTests.swift, Android
/// InterjectionTest.kt aynı ortak deneme dosyasını, interjections.json, okur).
/// </summary>
public class InterjectionTests
{
    private static readonly Frame Image = Frame.Blank(64, 64);

    [Fact]
    public void SharedInterjectionCases()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("interjections.json")));
        var root = fixture.RootElement;
        var only = root.GetProperty("only").EnumerateArray().Select(e => e.GetString()!).ToList();
        Assert.True(only.Count > 20);
        foreach (var text in only) Assert.True(Interjection.IsOnly(text), text);
        foreach (var text in root.GetProperty("not").EnumerateArray().Select(e => e.GetString()!))
            Assert.False(Interjection.IsOnly(text), text);
    }

    private static async Task<(FakeTranslator, FakeSender, List<string>)> Run(string line, bool showNames = true,
        Dictionary<string, string>? pack = null)
    {
        var sender = new FakeSender();
        var translator = new FakeTranslator();
        var log = new List<string>();
        var pipeline = new SubtitlePipeline(new FakeReader(line, line, line), translator, sender)
            { ShowSpeakerNames = showNames, Log = log.Add };
        if (pack is not null) pipeline.PackLookup = text => pack.TryGetValue(text, out var turkish) ? new PackMatch(turkish, []) : null;
        for (var i = 0; i < 3; i++)
        {
            await pipeline.ProcessAsync(Image, new CropRegion());
            await pipeline.WaitForTranslationsAsync();
        }
        return (translator, sender, log);
    }

    [Fact]
    public async Task InterjectionIsShownAsIsWithoutTheEngine()
    {
        var (translator, sender, log) = await Run("Hey!");
        Assert.Empty(translator.Requested);
        Assert.Equal(["Hey!"], sender.Sent);
        Assert.Contains(log, line => line.Contains("ünlem, aslı gösterildi"));
    }

    [Fact]
    public async Task SpeakerNameIsKeptOnInterjection()
    {
        var (translator, sender, _) = await Run("Lucia: Hey!");
        Assert.Empty(translator.Requested);
        Assert.Equal(["Lucia: Hey!"], sender.Sent);
        var (_, unnamed, _) = await Run("Lucia: Hey!", showNames: false);
        Assert.Equal(["Hey!"], unnamed.Sent);
    }

    [Fact]
    public async Task PackTranslationDoesNotOverrideInterjection()
    {
        var (translator, sender, _) = await Run("Oh, hey.", pack: new() { ["Oh, hey."] = "Ah, selam." });
        Assert.Empty(translator.Requested);
        Assert.Equal(["Oh, hey."], sender.Sent);
    }

    [Fact]
    public async Task InterjectionWithWordsIsTranslated()
    {
        var (translator, sender, _) = await Run("Hey, wait up!");
        Assert.Equal(["Hey, wait up!"], translator.Requested);
        Assert.Equal(["TR: Hey, wait up!"], sender.Sent);
    }
}
