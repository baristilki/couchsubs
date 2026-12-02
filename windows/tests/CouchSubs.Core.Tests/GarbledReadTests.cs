// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Yazı tanımanın bozuk okuması (<see cref="ScreenTextNoise.IsGarbled"/>): tireli sözcük ve "Mc"/"Mac" adı bozuk sayılmaz.
/// Kurallar ortak deneme dosyasından (core/Tests/CouchSubsCoreTests/Fixtures/garbled-reads.json; Mac GarbledReadTests.swift
/// ve Android GarbledReadTest.kt aynı dosyayı okur).
/// </summary>
public class GarbledReadTests
{
    [Fact]
    public void GarbledReadings()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("garbled-reads.json")));
        foreach (var vector in fixture.RootElement.GetProperty("garbled").EnumerateArray())
        {
            var text = vector.GetProperty("text").GetString()!;
            Assert.True(ScreenTextNoise.IsGarbled(text) == vector.GetProperty("garbled").GetBoolean(), text);
        }
    }
}
