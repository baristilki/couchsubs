// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>
/// "Yalnızca Oyun Paketi" (#1431): anahtar açıkken pakette eşleşmeyen okuma canlı çeviriye gitmez, kapalıyken gider;
/// paketler kullanılmıyorsa anahtar etkisizdir. Ortak deneme dosyası core/Tests/CouchSubsCoreTests/Fixtures/pack-only.json
/// (Mac PackOnlyTests.swift ve Android PackOnlyTest.kt aynı dosyayı okur).
/// </summary>
public class PackOnlyTests
{
    private sealed class Translator : ITextTranslator
    {
        public List<string> Requested { get; } = [];
        public Task<string> TranslateAsync(string text, CancellationToken cancellationToken = default)
        {
            lock (Requested) Requested.Add(text);
            return Task.FromResult("TR: " + GrowingLinesTests.Rot13(text));
        }
    }

    private static JsonElement Fixture() =>
        JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("pack-only.json"))).RootElement;

    private static bool Active(JsonElement item) => PackOnlyMode.Active(item.GetProperty("gamePacks").GetBoolean(),
        item.GetProperty("source").GetString()!, item.GetProperty("target").GetString()!, item.GetProperty("packOnly").GetBoolean());

    [Fact]
    public void Modes()
    {
        foreach (var item in Fixture().GetProperty("modes").EnumerateArray())
            Assert.True(Active(item) == item.GetProperty("active").GetBoolean(), item.ToString());
    }

    public static IEnumerable<object[]> Cases() =>
        Fixture().GetProperty("pipeline").EnumerateArray().Select(item => new object[] { item.GetProperty("name").GetString()! }).ToList();

    [Theory]
    [MemberData(nameof(Cases))]
    public async Task Pipeline(string name)
    {
        var item = Fixture().GetProperty("pipeline").EnumerateArray().First(c => c.GetProperty("name").GetString() == name);
        var settings = item.GetProperty("settings");
        var packs = settings.GetProperty("gamePacks").GetBoolean() && settings.GetProperty("source").GetString() == "en"
                    && settings.GetProperty("target").GetString() == "tr";
        var pack = item.GetProperty("pack").EnumerateObject().ToDictionary(p => p.Name, p => p.Value.GetString()!);
        var reads = new List<string>();
        foreach (var read in item.GetProperty("reads").EnumerateArray())
            for (var i = 0; i < read.GetProperty("times").GetInt32(); i++) reads.Add(read.GetProperty("text").GetString()!);
        var frameMs = item.GetProperty("frameMs").GetInt32();
        long clock = 0;
        var translator = new Translator();
        var sender = new FakeSender();
        var log = new List<string>();
        var pipeline = new SubtitlePipeline(new FakeReader([.. reads]), translator, sender, clock: () => clock)
            { PackOnly = Active(settings), Log = log.Add };
        if (packs) pipeline.PackLookup = text => pack.TryGetValue(text, out var turkish) ? new PackMatch(turkish, []) : null;
        foreach (var _ in reads)
        {
            await pipeline.ProcessAsync(Frame.Blank(64, 64), new CropRegion());
            await pipeline.WaitForTranslationsAsync();
            clock += frameMs;
        }
        await pipeline.WaitForTranslationsAsync();
        var shown = sender.Sent.Select(text => text.StartsWith("TR: ", StringComparison.Ordinal) ? GrowingLinesTests.Rot13(text[4..]) : text).ToList();
        var trace = $"{name}\nmotor: {string.Join(" | ", translator.Requested)}\ngösterilen: {string.Join(" | ", shown)}\n"
                    + $"temizleme: {sender.Clears}\n{string.Join("\n", log)}";
        var expect = item.GetProperty("expect");
        Assert.True(expect.GetProperty("engineCalls").EnumerateArray().Select(c => c.GetString()!).SequenceEqual(translator.Requested), trace);
        Assert.True(expect.GetProperty("shown").EnumerateArray().Select(c => c.GetString()!).SequenceEqual(shown), trace);
        Assert.True(sender.Clears >= expect.GetProperty("minClears").GetInt32(), trace);
        Assert.True(log.Any(line => line.Contains("pakette yok, atlandı")) == expect.GetProperty("skippedLog").GetBoolean(), trace);
    }
}
