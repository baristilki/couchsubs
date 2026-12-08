// SPDX-License-Identifier: AGPL-3.0-only
using System.Text.Json;
using CouchSubs.Core;

namespace CouchSubs.Core.Tests;

/// <summary>Tuş ipucu sayılmış yazının simgesiz okunuşu da çevrilmez (GitHub #1576). Mac/iPhone: LearnedPromptsTests.swift,
/// Android: LearnedPromptsTest.kt; üçü de learned-prompts.json'u okur.</summary>
public class LearnedPromptsTests
{
    [Fact]
    public void SharedVectors()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("learned-prompts.json")));
        foreach (var item in fixture.RootElement.GetProperty("cases").EnumerateArray())
        {
            var memory = new LearnedPrompts();
            foreach (var step in item.GetProperty("steps").EnumerateArray())
            {
                var text = step.GetProperty("text").GetString()!;
                Assert.True(memory.Drops(text) == step.GetProperty("drops").GetBoolean(), $"{item.GetProperty("name").GetString()}: {text}");
            }
        }
    }

    /// <summary>Tek okumada ipucu atılınca aynı okumadaki kesik sözcük/simge kırıntısı da atılır (#1677).</summary>
    [Fact]
    public void SharedReadings()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("learned-prompts.json")));
        var readings = fixture.RootElement.GetProperty("readings").EnumerateArray().ToList();
        Assert.NotEmpty(readings);
        foreach (var item in readings)
        {
            var memory = new LearnedPrompts();
            var lines = item.GetProperty("lines").EnumerateArray().Select(e => new TextLine(e.GetString()!)).ToList();
            var kept = item.GetProperty("kept").EnumerateArray().Select(e => e.GetString()!).ToList();
            var result = memory.Filter(new Reading(lines));
            Assert.True(kept.SequenceEqual(result.Lines.Select(line => line.Text)), item.GetProperty("name").GetString());
        }
    }

    /// <summary>Okumada simgesi bulunmuş satır kalır; ipucu atılır, sonraki karede simgesiz okunuşu da atılır.</summary>
    [Fact]
    public void FilterRemembersAcrossReadings()
    {
        var memory = new LearnedPrompts();
        var first = memory.Filter(new Reading([new TextLine("(8) Investigate"), new TextLine("We should go.")]));
        Assert.Equal(["We should go."], first.Lines.Select(line => line.Text));
        Assert.Empty(memory.Removed);
        var second = memory.Filter(new Reading([new TextLine("Investigate"), new TextLine("Fine.")]));
        Assert.Equal(["Fine."], second.Lines.Select(line => line.Text));
        Assert.Equal(["Investigate"], memory.Removed);
    }

    [Theory]
    [InlineData("equp", "equip", true)]
    [InlineData("equip", "equip", true)]
    [InlineData("rotote", "rotate", true)]
    [InlineData("eqp", "equip", false)]
    [InlineData("switch", "select", false)]
    public void OneEdit(string a, string b, bool expected) => Assert.Equal(expected, LearnedPrompts.OneEdit(a, b));
}
