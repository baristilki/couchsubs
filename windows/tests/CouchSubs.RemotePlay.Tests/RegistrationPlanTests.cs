// SPDX-License-Identifier: AGPL-3.0-only

namespace CouchSubs.RemotePlay.Tests;

/// <summary>Elle yazılan adreste konsol türü bilinmiyorken kayıt araması (#1672, CS-2FDD9Z). Android
/// <c>RegistrationPlanTest</c>, Mac/iPhone <c>RegistrationPlanTests</c> ile aynı durumlar.</summary>
public class RegistrationPlanTests
{
    private const string Host = "192.168.1.40";

    /// <summary>Sahte konsol: yalnız <paramref name="answers"/> adımında kaydı kabul eder, gerisinde arama yanıtsız kalır.</summary>
    private static Func<SearchStep, RegisteredConsole> FakeConsole(List<SearchStep> tried, Func<SearchStep, bool> answers) => step =>
    {
        tried.Add(step);
        if (!answers(step)) throw new RegistrationException(RegistrationFailure.NoAnswer, detail: "Regist timed out waiting for search response");
        return new RegisteredConsole(Host, "PS4-106", new byte[16], new byte[16], null, step.Target);
    };

    [Fact]
    public void UnknownKindTriesBothKindsInTurn()
    {
        Assert.Equal(
        [
            new SearchStep(ConsoleTarget.Ps5V1, RegistSearch.Direct), new SearchStep(ConsoleTarget.Ps4V10, RegistSearch.Direct),
            new SearchStep(ConsoleTarget.Ps5V1, RegistSearch.Direct), new SearchStep(ConsoleTarget.Ps4V10, RegistSearch.Open),
            new SearchStep(ConsoleTarget.Ps5V1, RegistSearch.Direct), new SearchStep(ConsoleTarget.Ps4V10, RegistSearch.Broadcast),
        ], Registration.SearchSteps(null, Host));
        // Tür biliniyorsa eski plan: PS5 hep doğrudan, PS4 doğrudan → bağlanmamış soket → yayın.
        Assert.Equal([RegistSearch.Direct, RegistSearch.Direct, RegistSearch.Direct], Registration.SearchSteps(ConsoleTarget.Ps5V1, Host).Select(s => s.Mode));
        Assert.Equal([RegistSearch.Direct, RegistSearch.Open, RegistSearch.Broadcast], Registration.SearchSteps(ConsoleTarget.Ps4V9, Host).Select(s => s.Mode));
    }

    /// <summary>Yoklamaya yanıt vermeyen, yalnız PS4 yayın yolunda yanıt veren konsol PS4 olarak kaydedilir.</summary>
    [Fact]
    public void Ps4AnsweringOnlyOnTheBroadcastPathIsRegisteredAsPs4()
    {
        var tried = new List<SearchStep>();
        var log = new List<string>();
        var console = Registration.RunSteps(Host, null, FakeConsole(tried, s => s.Kind == ConsoleKind.PS4 && s.Mode == RegistSearch.Broadcast), log.Add);
        Assert.Equal(ConsoleKind.PS4, console.Kind);
        Assert.Equal(ConsoleTarget.Ps4V10, console.Target);
        Assert.Equal(6, tried.Count);
        Assert.StartsWith("Konsol türü bilinmiyor", log[0]);
        Assert.Contains("PS4 kayıt araması ağa yayınla, 255.255.255.255 (deneme 6)", log);
        Assert.Contains("PS5 kayıt araması doğrudan (deneme 1)", log);
    }

    /// <summary>Hiçbir yol yanıt vermezse hata türsüz: ileti "Konsol yanıt vermedi" der, "PS5" demez.</summary>
    [Fact]
    public void NoAnswerOnAnyPathIsNeutral()
    {
        var error = Assert.Throws<RegistrationException>(() => Registration.RunSteps(Host, null, FakeConsole([], _ => false)));
        Assert.Equal(RegistrationFailure.NoAnswer, error.Failure);
        Assert.Null(error.Console);
        Assert.Equal("Konsol yanıt vermedi. Telefon ve konsol aynı Wi-Fi'da mı?",
                     ConsoleNames.Label(error.Console, "PS5 yanıt vermedi. Telefon ve PS5 aynı Wi-Fi'da mı?"));
    }

    /// <summary>Konsol PS4 aramasına yanıt verip kodu reddederse plan durur, hata PS4'ün adıyla yazılır.</summary>
    [Fact]
    public void AnsweredFailureStopsAndNamesTheKind()
    {
        var tried = new List<SearchStep>();
        var error = Assert.Throws<RegistrationException>(() => Registration.RunSteps(Host, null, step =>
        {
            tried.Add(step);
            throw step.Kind == ConsoleKind.PS4
                ? new RegistrationException(RegistrationFailure.WrongCode)
                : new RegistrationException(RegistrationFailure.NoAnswer);
        }));
        Assert.Equal(RegistrationFailure.WrongCode, error.Failure);
        Assert.Equal(ConsoleKind.PS4, error.Console);
        Assert.Equal(2, tried.Count);
    }

    /// <summary>"Connection refused" türü göstermez: tür bilinmiyorken hata nötr kalır.</summary>
    [Fact]
    public void RefusedSearchDoesNotNameAKind()
    {
        var error = Assert.Throws<RegistrationException>(() => Registration.RunSteps(Host, null,
            _ => throw new RegistrationException(RegistrationFailure.PairingClosed)));
        Assert.Equal(RegistrationFailure.PairingClosed, error.Failure);
        Assert.Null(error.Console);
    }

    /// <summary>Elle seçilen PS5 eski davranışla aranır (yalnız PS5, üç doğrudan deneme).</summary>
    [Fact]
    public void ChosenPs5StaysOnItsOwnPath()
    {
        var tried = new List<SearchStep>();
        var error = Assert.Throws<RegistrationException>(() => Registration.RunSteps(Host, ConsoleTarget.Ps5V1, FakeConsole(tried, _ => false)));
        Assert.Equal(ConsoleKind.PS5, error.Console);
        Assert.Equal(3, tried.Count);
        Assert.All(tried, step => Assert.True(step.Kind == ConsoleKind.PS5 && step.Mode == RegistSearch.Direct));
    }

    [Theory]
    [InlineData("PS5'i eşle", "Konsolu eşle")]
    [InlineData("PS5'e bağlanılıyor… Bu 30 saniye kadar sürebilir.", "Konsola bağlanılıyor… Bu 30 saniye kadar sürebilir.")]
    [InlineData("PS5'te Ayarlar › Sistem açık mı; PS5'in kodu.", "Konsolda Ayarlar › Sistem açık mı; konsolun kodu.")]
    [InlineData("Couldn't connect to the PS5", "Couldn't connect to the console")]
    [InlineData("The PS5 did not answer. Make sure it is on.", "The console did not answer. Make sure it is on.")]
    [InlineData("Searching for the PS5 / PS4", "Searching for the PS5 / PS4")]
    public void NeutralTextsNameNoConsole(string text, string expected) => Assert.Equal(expected, ConsoleNames.Neutral(text));

    [Fact]
    public void LabelUsesTheKnownKind()
    {
        Assert.Equal("PS4'ü eşle", ConsoleNames.Label(ConsoleKind.PS4, "PS5'i eşle"));
        Assert.Equal("PS5'i eşle", ConsoleNames.Label(ConsoleKind.PS5, "PS5'i eşle"));
    }
}
