// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>
/// #1555, #1385: kısa satırlara sarılmış cümle (GTA 6 haritasının dar kartı, başlığı okunmamış) tek paragraf çevrilir; menü
/// sütunu ve tuş etiketleri satır satır kalır. Ortak deneme dosyası core/Tests/CouchSubsCoreTests/Fixtures/wrapped-card.json
/// (Mac WrappedCardTests.swift, Android WrappedCardTest.kt aynı dosyayı okur).
/// </summary>
public class WrappedCardTests
{
    [Fact]
    public void WrappedCardLinesStayOneParagraph()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("wrapped-card.json")));
        foreach (var vector in fixture.RootElement.GetProperty("cases").EnumerateArray())
        {
            var name = vector.GetProperty("name").GetString()!;
            List<TextLine> lines = [.. vector.GetProperty("lines").EnumerateArray().Select(item =>
            {
                var b = item.GetProperty("box").EnumerateArray().Select(v => v.GetDouble()).ToArray();
                return new TextLine(item.GetProperty("text").GetString()!, new TextBox(b[0], b[1], b[2], b[3]));
            })];
            var expected = vector.GetProperty("groups").EnumerateArray()
                .Select(group => string.Join("|", group.EnumerateArray().Select(p => p.GetString()))).ToList();
            Assert.True(vector.GetProperty("wrapped").GetBoolean() == (RegionWatcher.WrappedRun(lines) is not null), name);
            var actual = RegionWatcher.AutoGroups(lines, menuRows: false).Select(group => string.Join("|", group.Paragraphs)).ToList();
            Assert.True(expected.SequenceEqual(actual), $"{name}: {string.Join(" / ", actual)}");
        }
    }
}
