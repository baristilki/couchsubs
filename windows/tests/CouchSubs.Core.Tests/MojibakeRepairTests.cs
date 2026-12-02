// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Bozuk kodlamalı çeviri onarımı (#1551): Mac/iPhone AITranslationTests.testSharedMojibakeCases ve Android
/// MojibakeRepairTest ile aynı ortak deneme dosyası (mojibake-repair.json).
/// </summary>
public class MojibakeRepairTests
{
    public static IEnumerable<object[]> Cases()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("mojibake-repair.json")));
        foreach (var item in fixture.RootElement.EnumerateArray())
            yield return [item.GetProperty("note").GetString()!, item.GetProperty("input").GetString()!,
                          item.GetProperty("repaired").GetString()!, item.GetProperty("broken").GetBoolean()];
    }

    [Theory]
    [MemberData(nameof(Cases))]
    public void SharedMojibakeCases(string note, string input, string repaired, bool broken)
    {
        Assert.False(string.IsNullOrEmpty(note));
        var result = MojibakeRepair.Repair(input);
        Assert.Equal(repaired, result);
        Assert.Equal(broken, MojibakeRepair.IsBroken(result));
    }
}
