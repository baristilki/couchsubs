// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;

namespace CouchSubs.Core.Tests;

/// <summary>
/// GTA 6 telefonu: kısmi yayında çevrilmemiş balon İngilizce sızmaz; ekranda tam sohbet varken gelen bildirim
/// ilk seferde bütün olarak çıkar ve gösterilen sohbet bir an silinmez (Mac ve Android <c>PhoneRegionSession.items</c>
/// de çevrilmemiş balonu atlar). Metinler uydurmadır.
/// </summary>
public partial class RegionWatcherTests
{
    private static TextLine NotifBubble(string text, double top, double height = .025)
    {
        var box = new TextBox(.30, top, .92, top + height);
        return new TextLine(text, box) { PhoneBox = box };
    }

    /// <summary>Gönderilen metnin satırları: iletişim adı (çevrilmez) ya da çevrilmiş satır.</summary>
    private static string[] NotifLines(Server server, int index) =>
        server.Sent[index].Text.Split('\n', StringSplitOptions.RemoveEmptyEntries);

    /// <summary>
    /// X (GTA 6, telefon): bildirim gelirken önce yarım çıkıyor (bir balonu Türkçe, öteki İngilizce), sonraki turda
    /// ekrandan kalkıyor, üçüncü turda bütünüyle geri geliyordu. Ekranda tam sohbet dururken ilk balon tek başına
    /// gösterilmemeli: bildirim ilk seferde bütün ve yalnız Türkçe çıkmalı.
    /// </summary>
    [Fact]
    public async Task ArrivingNotificationIsShownWholeAndNeverHalfTranslated()
    {
        const string shown = "Wait here, I will be right back.";
        const string first = "Meet me at the docks tonight.";
        const string second = "Bring the package with you.";
        const string contact = "Rose, Jason";

        var header = NotifBubble(contact, .07);
        var chat = NotifBubble(shown, .53);
        var reader = new Reader { Lines = [header, chat] };
        var server = new Server();
        var translator = new Translator { Map = text => "TR[" + text + "]" };
        var watcher = new RegionWatcher(reader, translator, server);
        using var lifetime = new CancellationTokenSource();
        var phone = Phone with { PanelLifetime = lifetime.Token, Region = new CropRegion(0, 1, 0, 1) };

        await watcher.PassAsync(Shade(20), [phone]);
        await watcher.PassAsync(Shade(90), [phone]);
        var shownSends = server.Sent.Count;
        Assert.True(shownSends > 0);

        // İki AYRI balon (aralarında boşluk): kısmi gösterim yolunu tetikleyen durum.
        reader.Lines = [header, chat, NotifBubble(first, .61), NotifBubble(second, .72)];
        foreach (byte shade in new byte[] { 160, 90, 170, 100, 180, 110 })
            await watcher.PassAsync(Shade(shade), [phone]);

        var after = Enumerable.Range(shownSends, server.Sent.Count - shownSends).ToList();
        Assert.NotEmpty(after);
        foreach (var index in after)
        {
            var lines = NotifLines(server, index);
            // Gösterilen sohbet bir an silinmez.
            Assert.NotEmpty(lines);
            // Hiçbir gönderim yarım çeviri taşımaz: iletişim adı dışındaki her satır çevrilmiştir.
            Assert.All(lines.Where(line => line != contact), line => Assert.StartsWith("TR[", line));
            if (server.Blocks[index] is { } blocks)
                Assert.All(blocks.Where(b => b.Source != contact), b => Assert.StartsWith("TR[", b.Translation));
        }
        // Bildirimin ilk göründüğü gönderimde iki balon da hazırdır.
        var arrival = after.First(index => server.Sent[index].Text.Contains("TR[" + first + "]"));
        Assert.Contains("TR[" + second + "]", server.Sent[arrival].Text);
    }

    private static Frame ChangedPhoneScreen(int bandTop)
    {
        var frame = GamePhoneTrackerTests.PhoneFrame();
        for (var y = bandTop; y < bandTop + 16; y++)
            Array.Fill(frame.Pixels, (byte)40, y * frame.Stride + 170 * 4, 40 * 4);
        return frame;
    }

    /// <summary>
    /// Boş ekranda ilk balon hızlı çevrilirken (#1207), Yanda Panel kipinde (<c>keepUnchanged</c> açık) henüz
    /// çevrilmemiş ikinci balon İngilizce sızmaz; sonraki turda eklenince iki balon birden Türkçe görünür.
    /// </summary>
    [Fact]
    public async Task InitialPartialPhonePublishNeverLeaksUntranslatedEnglish()
    {
        const string contact = "Rose, Jason";
        const string first = "Meet me at the docks tonight.";
        const string second = "Bring the package with you.";

        var phoneFrame = GamePhoneTrackerTests.PhoneFrame();
        var tracker = new GamePhoneTracker();
        tracker.TrySample(phoneFrame, 0, out _);
        tracker.TrySample(phoneFrame, 400, out var region);
        Assert.NotNull(region);

        using var lifetime = new CancellationTokenSource();
        var area = tracker.WithPose(Phone with { Region = region, PanelLifetime = lifetime.Token });
        var reader = new Reader { Lines = [NotifBubble(contact, .07), NotifBubble(first, .53), NotifBubble(second, .70)] };
        var server = new Server();
        var translator = new Translator { Map = text => "TR[" + text + "]" };
        var watcher = new RegionWatcher(reader, translator, server);

        await watcher.PassAsync(GamePhoneTrackerTests.PhoneFrame(), [area]);
        Assert.Equal([first], translator.Calls);
        Assert.DoesNotContain(second, server.Sent[^1].Text);
        Assert.Contains("TR[" + first + "]", server.Sent[^1].Text);
        if (server.Blocks[^1] is { } firstBlocks)
            Assert.DoesNotContain(firstBlocks, block => block.Source == second || block.Translation == second);

        await watcher.PassAsync(ChangedPhoneScreen(60), [area]);
        Assert.Equal([first, second], translator.Calls);
        Assert.Contains("TR[" + first + "]", server.Sent[^1].Text);
        Assert.Contains("TR[" + second + "]", server.Sent[^1].Text);
    }

    /// <summary>
    /// Tam gösterilen bir sohbetten tamamen yeni bir sohbete geçildiğinde (korunan balon 0 → ekran temizlenir)
    /// <c>RenderedPhoneParagraphs</c> sıfırlanır; böylece #1207'nin ilk balonu hızlı hazırlama yolu yeni sohbette
    /// çalışır ve kalan balonlar İngilizce sızmaz.
    /// </summary>
    [Fact]
    public async Task SwitchingFromFullChatToNewChatShowsFirstBubbleFastWithoutLeakingEnglish()
    {
        const string contactA = "Rose, Jason";
        const string shownA = "Wait here, I will be right back.";
        const string contactB = "Cal, Brian";
        const string firstB = "Meet me at the docks tonight.";
        const string secondB = "Bring the package with you.";

        var phoneFrame = GamePhoneTrackerTests.PhoneFrame();
        var tracker = new GamePhoneTracker();
        tracker.TrySample(phoneFrame, 0, out _);
        tracker.TrySample(phoneFrame, 400, out var region);
        Assert.NotNull(region);

        using var lifetime = new CancellationTokenSource();
        var area = tracker.WithPose(Phone with { Region = region, PanelLifetime = lifetime.Token });
        var reader = new Reader { Lines = [NotifBubble(contactA, .07), NotifBubble(shownA, .53)] };
        var server = new Server();
        var translator = new Translator { Map = text => "TR[" + text + "]" };
        var watcher = new RegionWatcher(reader, translator, server);

        await watcher.PassAsync(GamePhoneTrackerTests.PhoneFrame(), [area]);
        Assert.Contains("TR[" + shownA + "]", server.Sent[^1].Text);

        reader.Lines = [NotifBubble(contactB, .07), NotifBubble(firstB, .53), NotifBubble(secondB, .70)];
        await watcher.PassAsync(ChangedPhoneScreen(60), [area]);

        Assert.Equal([shownA, firstB], translator.Calls);
        Assert.Contains("TR[" + firstB + "]", server.Sent[^1].Text);
        Assert.DoesNotContain(secondB, server.Sent[^1].Text);
        if (server.Blocks[^1] is { } switchedBlocks)
            Assert.DoesNotContain(switchedBlocks, block => block.Source == secondB || block.Translation == secondB);

        await watcher.PassAsync(ChangedPhoneScreen(90), [area]);
        Assert.Equal([shownA, firstB, secondB], translator.Calls);
        Assert.Contains("TR[" + firstB + "]", server.Sent[^1].Text);
        Assert.Contains("TR[" + secondB + "]", server.Sent[^1].Text);
    }
}
