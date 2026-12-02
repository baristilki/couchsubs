// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>"Ekranı Karart" durum makinesi (#1584). Mac ScreenDimmerTests.swift ve Android ScreenDimmerTest.kt aynı durumları koşar.</summary>
public class ScreenDimmerTests
{
    [Fact]
    public void DimSavesBrightnessAndWakeRestoresIt()
    {
        var dimmer = new ScreenDimmer();
        Assert.True(dimmer.Dim(0.8, translating: true));
        Assert.True(dimmer.IsDimmed);
        Assert.Equal(0.8, dimmer.SavedBrightness);
        // İkinci basış bir şey değiştirmez; saklı parlaklık karartılmış değerle ezilmez.
        Assert.False(dimmer.Dim(ScreenDimmer.DimmedBrightness, translating: true));
        Assert.Equal(0.8, dimmer.SavedBrightness);
        var wake = dimmer.WakeUp(ScreenDimmer.WakeReason.Touch);
        Assert.Equal(new ScreenDimmer.Wake(0.8, ScreenDimmer.WakeReason.Touch), wake);
        Assert.Equal("ekran açıldı (dokunuldu)", wake!.LogLine);
        Assert.False(dimmer.IsDimmed);
        Assert.Null(dimmer.SavedBrightness);
        Assert.Null(dimmer.WakeUp(ScreenDimmer.WakeReason.Touch));
        Assert.Equal("ekran karartıldı (elle)", ScreenDimmer.DimmedLine(automatic: false));
    }

    [Fact]
    public void DimNeedsTranslation()
    {
        var dimmer = new ScreenDimmer();
        Assert.False(dimmer.Dim(0.5, translating: false));
        Assert.False(dimmer.IsDimmed);
    }

    [Fact]
    public void BackgroundWakes()
    {
        var dimmer = new ScreenDimmer();
        Assert.True(dimmer.Dim(0.4, translating: true));
        var wake = dimmer.WakeUp(ScreenDimmer.WakeReason.Background);
        Assert.Equal(0.4, wake!.Brightness);
        Assert.Equal("ekran açıldı (uygulama arka plana geçti)", wake.LogLine);
        Assert.False(dimmer.IsDimmed);
    }

    [Fact]
    public void TranslationStopWakes()
    {
        var dimmer = new ScreenDimmer();
        Assert.True(dimmer.Dim(null, translating: true));
        var wake = dimmer.WakeUp(ScreenDimmer.WakeReason.TranslationStopped);
        // Masaüstünde parlaklık hiç okunmaz: geri yüklenecek değer yok.
        Assert.Equal(new ScreenDimmer.Wake(null, ScreenDimmer.WakeReason.TranslationStopped), wake);
        Assert.Equal("ekran açıldı (çeviri durdu)", wake!.LogLine);
    }

    [Fact]
    public void AutoDimOncePerSession()
    {
        var dimmer = new ScreenDimmer();
        Assert.False(dimmer.StreamingStarted(autoDim: false, 0.7));
        Assert.True(dimmer.StreamingStarted(autoDim: true, 0.7));
        Assert.Equal("ekran karartıldı (çeviri başlayınca)", ScreenDimmer.DimmedLine(automatic: true));
        dimmer.WakeUp(ScreenDimmer.WakeReason.Touch);
        // Kullanıcı açtı; bağlantı kopup yeniden gelince ekran yine kararmaz.
        Assert.False(dimmer.StreamingStarted(autoDim: true, 0.7));
        Assert.False(dimmer.IsDimmed);
        // Çeviri durup yeniden başlayınca yine kararır.
        Assert.Null(dimmer.WakeUp(ScreenDimmer.WakeReason.TranslationStopped));
        Assert.True(dimmer.StreamingStarted(autoDim: true, 0.6));
        Assert.Equal(0.6, dimmer.SavedBrightness);
    }

    [Fact]
    public void HintMovesEachTime()
    {
        var dimmer = new ScreenDimmer();
        var spots = new List<ScreenDimmer.HintSpot>();
        for (var i = 0; i < 3; i++)
        {
            Assert.True(dimmer.Dim(1, translating: true));
            spots.Add(dimmer.Spot);
            dimmer.WakeUp(ScreenDimmer.WakeReason.Touch);
        }
        Assert.Equal(new ScreenDimmer.HintSpot(0.5, 0.5), spots[0]);
        Assert.NotEqual(spots[0], spots[1]);
        Assert.NotEqual(spots[1], spots[2]);
        foreach (var spot in ScreenDimmer.HintSpots)
            Assert.True(spot.X is >= 0.1 and <= 0.9 && spot.Y is >= 0.1 and <= 0.9);
        Assert.True(ScreenDimmer.AllowedOnPhone(showsSubtitlesOnPhone: false));
        Assert.False(ScreenDimmer.AllowedOnPhone(showsSubtitlesOnPhone: true));
    }
}
