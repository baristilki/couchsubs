// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>
/// #1385: hazır alanın kenarından taşan yazı yarım çevrilmez. GTA 6 haritasının görev kartı mesaj alanına taşınca
/// açıklamanın kesik satırları ("motel room.", "cklace as") tek başına çevrilip açıklamanın ortasına küçük örtülerle
/// biniyordu; yardım alanı Hikâye listesinin yalnız ilk satırlarını çeviriyordu. Ortak deneme dosyası
/// core/Tests/CouchSubsCoreTests/Fixtures/preset-edge.json (Mac PresetEdgeTests.swift, Android PresetEdgeTest.kt aynı
/// dosyayı okur).
/// </summary>
public class PresetEdgeTests
{
    private static JsonElement Root()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("preset-edge.json")));
        return fixture.RootElement.Clone();
    }

    private static TextLine Line(JsonElement element)
    {
        double[] b = [.. element.GetProperty("box").EnumerateArray().Select(v => v.GetDouble())];
        return new TextLine(element.GetProperty("text").GetString()!, new TextBox(b[0], b[1], b[2], b[3]));
    }

    private static readonly WatchedArea Messages = GameAreaPresets.Areas("GTA 6").First(a => a.Id == GameAreaPresets.PhoneId);
    private static readonly WatchedArea Help = GameAreaPresets.Areas("GTA 6").First(a => a.Id == GameAreaPresets.HelpId);

    [Fact]
    public void CutParagraphAtTheMessagesEdge()
    {
        foreach (var vector in Root().GetProperty("messages").EnumerateArray())
        {
            var name = vector.GetProperty("name").GetString()!;
            var items = vector.GetProperty("lines").EnumerateArray().ToList();
            List<TextLine> lines = [.. items.Select(Line)];
            var expected = items.Select(item => item.GetProperty("cut").GetBoolean()).ToArray();
            Assert.True(expected.SequenceEqual(RegionWatcher.PresetCut(lines, Messages.Region)), name);
            var candidate = RegionWatcher.MakeCandidate(new Reading(lines), Messages.Region, styled: true, kind: ScreenTextKind.Phone);
            var joined = string.Join(' ', candidate.Paragraphs);
            foreach (var item in items)
            {
                var text = item.GetProperty("text").GetString()!;
                Assert.True(joined.Contains(text) == !item.GetProperty("cut").GetBoolean(), $"{name}: {text} in {joined}");
            }
        }
    }

    [Fact]
    public void ListRunningOutOfTheHelpArea()
    {
        foreach (var vector in Root().GetProperty("help").EnumerateArray())
        {
            var name = vector.GetProperty("name").GetString()!;
            List<TextLine> lines = [.. vector.GetProperty("lines").EnumerateArray().Select(Line)];
            var list = vector.GetProperty("list").GetBoolean();
            Assert.True(RegionWatcher.ListCutAtAreaBottom(lines, Help.Region) == list, name);
            var candidate = RegionWatcher.MakeCandidate(new Reading(lines), Help.Region, styled: true, kind: ScreenTextKind.Help);
            Assert.True(candidate.Paragraphs.Count == 0 == list, name);
        }
    }
}
