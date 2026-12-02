// SPDX-License-Identifier: AGPL-3.0-only

using System.Globalization;
using System.IO.Compression;
using System.Text;
using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>
/// "Günlüğü gönder"in "=== çökme özetleri ===" bölümü (Mac/iPhone CrashSummariesTests.swift ve Android
/// CrashSummariesTest.kt ile aynı ortak deneme dosyası crash-section.json).
/// </summary>
public class CrashSummariesTests
{
    private static DateTime Date(string text) => DateTime.ParseExact(text, "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);

    public static IEnumerable<object[]> Cases()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("crash-section.json")));
        foreach (var item in fixture.RootElement.EnumerateArray())
            yield return [item.GetRawText()];
    }

    [Theory]
    [MemberData(nameof(Cases))]
    public void SectionMatchesMacAndAndroid(string json)
    {
        using var item = JsonDocument.Parse(json);
        var root = item.RootElement;
        var summaries = root.GetProperty("summaries").EnumerateArray()
            .Select(s => new CrashSummary(s.GetProperty("name").GetString()!, Date(s.GetProperty("date").GetString()!), s.GetProperty("text").GetString()!))
            .ToList();
        var actual = CrashSummaries.Section(summaries, Date(root.GetProperty("now").GetString()!),
            root.GetProperty("maxCount").GetInt32(), root.GetProperty("maxBytes").GetInt32());
        Assert.Equal(root.GetProperty("expected").GetString(), actual);
    }

    /// <summary>"önceki oturum beklenmedik bitti" satırı dört platformda aynı (unexpected-end.json).</summary>
    [Fact]
    public void UnexpectedEndLineMatchesOtherPlatforms()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("unexpected-end.json")));
        var root = fixture.RootElement;
        var last = root.GetProperty("lastLine");
        var found = CrashSummaries.LastLogLine(last.GetProperty("lines").EnumerateArray().Select(l => l.GetString()!),
            Date(last.GetProperty("before").GetString()!));
        Assert.NotNull(found);
        Assert.Equal(Date(last.GetProperty("expectedAt").GetString()!), found.Value.At);
        Assert.Equal(last.GetProperty("expectedLine").GetString(), found.Value.Line);
        Assert.Null(CrashSummaries.LastLogLine(["satır", "[2026-11-30 12:00:00] sonra"], Date("2026-11-30 11:00:00")));
        foreach (var item in root.GetProperty("lines").EnumerateArray())
        {
            DateTime? at = item.GetProperty("lastAt").ValueKind == JsonValueKind.Null ? null : Date(item.GetProperty("lastAt").GetString()!);
            var line = item.GetProperty("lastLine").ValueKind == JsonValueKind.Null ? null : item.GetProperty("lastLine").GetString();
            Assert.Equal(item.GetProperty("expected").GetString(),
                CrashSummaries.UnexpectedEndLine(Date(item.GetProperty("started").GetString()!), at, line));
        }
    }

    [Fact]
    public void BigSummaryStaysUnderLimit()
    {
        var text = string.Join("\n", Enumerable.Range(1, 20_000).Select(i => $"satır {i} çökme ayrıntısı"));
        var clipped = CrashSummaries.Clip(text, CrashSummaries.MaxBytes);
        Assert.True(Encoding.UTF8.GetByteCount(clipped) <= CrashSummaries.MaxBytes);
        Assert.StartsWith("satır 1 çökme", clipped);
        Assert.EndsWith("satır 20000 çökme ayrıntısı", clipped);
        Assert.Contains("satır atlandı", clipped);
    }

    [Fact]
    public void SendTextEndsWithCrashSummariesWithoutDumps()
    {
        var logs = PackFixtures.TemporaryDirectory();
        var crashes = Path.Combine(logs, "cokme");
        Directory.CreateDirectory(crashes);
        var now = DateTime.Now;
        File.WriteAllText(Path.Combine(logs, "altyazi.log"), "satır\n");
        File.WriteAllText(Path.Combine(crashes, "cokme-20261130-101500-4242.txt"),
            "CouchSubs çökme kaydı\r\n" +
            $"Zaman: {now.AddMinutes(-5).ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)}\r\n" +
            "Süreç: 4242\r\nİstisna kodu: 0xC0000409\r\nModül: C:\\Users\\Ahmet Yılmaz\\AppData\\Local\\CouchSubs\\current\\x.dll\r\n");
        File.WriteAllBytes(Path.Combine(crashes, "cokme-20261130-101500-4242.dmp"), [0x4D, 0x44, 0x4D, 0x50]);
        File.WriteAllText(Path.Combine(crashes, "oturum.txt"), "4242|2026-11-30 10:00:00");
        var old = Path.Combine(crashes, "cokme-20261101-101500-1.txt");
        File.WriteAllText(old, "İstisna kodu: 0xC0000005\r\neski\r\n");
        File.SetLastWriteTime(old, now.AddDays(-8));

        var text = LogShare.Combined(logs, "CouchSubs 0.1.0", now, crashes);
        Assert.Contains("===== altyazi.log =====", text);
        Assert.Contains("\n\n=== çökme özetleri ===\n\n--- cokme-20261130-101500-4242.txt (", text);
        Assert.Contains("İstisna kodu: 0xC0000409", text);
        Assert.Contains(@"C:\Users\***\AppData", text);
        Assert.DoesNotContain("Yılmaz", text);
        Assert.DoesNotContain("MDMP", text);
        Assert.DoesNotContain("4242|", text);
        Assert.DoesNotContain("eski", text);
        Assert.EndsWith("x.dll\n", text);
        // Klasör verilmezse bölüm eklenmez (eski biçim).
        Assert.DoesNotContain("çökme özetleri", LogShare.Combined(logs, "CouchSubs 0.1.0", now));

        var zip = LogShare.MakeZip(logs, PackFixtures.TemporaryDirectory(), "CouchSubs 0.1.0", now, crashes);
        using var archive = ZipFile.OpenRead(zip);
        Assert.Contains(archive.Entries, e => e.FullName == "CouchSubs-gunluk/cokme-ozetleri.txt");
        Assert.DoesNotContain(archive.Entries, e => e.FullName.EndsWith(".dmp", StringComparison.Ordinal));
    }
}
