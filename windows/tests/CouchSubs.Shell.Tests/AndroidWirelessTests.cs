// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;
using CouchSubs.Core.LgTv;

namespace CouchSubs.Shell.Tests;

/// <summary>
/// Android 11+ kablosuz hata ayıklama formu (#1433): adres, eşleme penceresinin adresi ve kod denetlenir; kurulum ağ taranmadan
/// formdaki adres ve portla, ilk kurulumda eşleme koduyla başlar (Mac, iPhone ve Android ile aynı kural).
/// </summary>
public class AndroidWirelessTests
{
    [Fact]
    public void AddressWithoutPortIsLookedUpOnTheNetwork()
    {
        // İlk gerçek kullanıcı (TCL, #1433) yalnız IP yazdı: istek port 0 ile döner, port ağda aranır.
        Assert.Equal(new AndroidWireless("192.168.1.13", 0), AndroidWireless.Parse("192.168.1.13", "", "").Request);
        Assert.Equal(new AndroidWireless("192.168.1.13", 0), AndroidWireless.Parse("192,168,1,13", "", "").Request);
        Assert.Equal(AndroidWireless.NeedPortMessage, AndroidWireless.Parse("", "", "").Problem);
    }

    [Fact]
    public async Task MissingPortIsFilledFromTheNetwork()
    {
        var paired = 0;
        var (request, problem) = await AndroidWireless.ResolvePortAsync(new AndroidWireless("192.168.1.13", 0, 37099, "482913"),
            _ => Task.FromResult<int?>(41234), _ => { paired++; return Task.CompletedTask; });
        Assert.Null(problem);
        // Port bulundu: eşleme kurulumda yapılır (kod kurulum isteğinde kalır).
        Assert.Equal(new AndroidWireless("192.168.1.13", 41234, 37099, "482913"), request);
        Assert.Equal(0, paired);
    }

    [Fact]
    public async Task MissingPortWithoutCodeAsksForThePort()
    {
        var (request, problem) = await AndroidWireless.ResolvePortAsync(new AndroidWireless("192.168.1.13", 0),
            _ => Task.FromResult<int?>(null), _ => throw new InvalidOperationException("eşleme beklenmiyor"));
        Assert.Null(request);
        Assert.Equal(AndroidWireless.NeedPortMessage, problem);
        Assert.Contains("Settings › Developer options › Wireless debugging", problem);
        Assert.Contains("“Pair device with pairing code” window is a different one", problem);
    }

    [Fact]
    public async Task PairingIsNotWastedWhenThePortIsMissing()
    {
        // Port bulunamadı ama kod var: eşleme yine yapılır, sonra bir kez daha aranır.
        var pairings = new List<AndroidWireless>();
        var answers = new Queue<int?>([null, null]);
        var (request, problem) = await AndroidWireless.ResolvePortAsync(new AndroidWireless("192.168.1.13", 0, 37099, "482913"),
            _ => Task.FromResult(answers.Dequeue()), pairing => { pairings.Add(pairing); return Task.CompletedTask; });
        Assert.Null(request);
        Assert.Equal(AndroidWireless.PairedNeedPortMessage, problem);
        Assert.Single(pairings);

        // Eşlemeden sonra TV hizmeti duyurdu: kurulum kodsuz sürer.
        answers = new Queue<int?>([null, 41234]);
        (request, problem) = await AndroidWireless.ResolvePortAsync(new AndroidWireless("192.168.1.13", 0, 37099, "482913"),
            _ => Task.FromResult(answers.Dequeue()), _ => Task.CompletedTask);
        Assert.Null(problem);
        Assert.Equal(new AndroidWireless("192.168.1.13", 41234), request);
        Assert.False(request!.Pairs);
    }

    [Fact]
    public void AlreadyPairedTvNeedsNoCode() =>
        Assert.Equal(new AndroidWireless("192.168.1.13", 46873), AndroidWireless.Parse(" 192.168.1.13:46873 ", "", "").Request);

    [Fact]
    public void CodeNeedsThePairingWindowAndSixDigits()
    {
        Assert.Equal(AndroidWireless.NeedPairPortMessage, AndroidWireless.Parse("192.168.1.13:46873", "", "482913").Problem);
        Assert.Equal(AndroidWireless.NeedCodeMessage, AndroidWireless.Parse("192.168.1.13:46873", "192.168.1.13:37099", "4829").Problem);
        var request = AndroidWireless.Parse("192.168.1.13:46873", "192.168.1.13:37099", "482 913").Request;
        Assert.Equal(new AndroidWireless("192.168.1.13", 46873, 37099, "482913"), request);
        Assert.True(request!.Pairs);
        // Yalnız port yazılırsa TV'nin adresi kullanılır.
        Assert.Equal(37099, AndroidWireless.Parse("192.168.1.13:46873", "37099", "482913").Request?.PairPort);
    }

    [Fact]
    public async Task WirelessFormInstallsWithoutScanningAndKeepsTheTv()
    {
        var services = new FakeServices();
        services.Bundled[TvBrand.AndroidTv] = new BundledTvApp("couchsubs-androidtv_0.9.129.apk", "0.9.129");
        var store = new MemoryStore();
        var controller = AppControllerTests.Make(services, store);
        await controller.PairAsync(new LgTv("TCL 65C8L", "192.168.1.13", TvBrand.AndroidTv));
        // 5555 kapalı: hata ayıklama kapalı görünür, form çıkar.
        Assert.Equal(TvAppKind.DevModeOff, controller.TvApp.Kind);

        // Yalnız IP ve ağda bulunamadı: port istenir, kurulum başlamaz.
        Assert.Equal(AndroidWireless.NeedPortMessage, await controller.InstallAndroidTvWirelessAsync("192.168.1.13", "", ""));
        Assert.Empty(services.AndroidWirelessRequests);
        Assert.Null(await controller.InstallAndroidTvWirelessAsync("192.168.1.13:46873", "192.168.1.13:37099", "482913"));
        Assert.Equal(new TvAppState(TvAppKind.UpToDate, "0.9.129"), controller.TvApp);
        Assert.Equal(new AndroidWireless("192.168.1.13", 46873, 37099, "482913"), services.AndroidWirelessRequests.Last());
        Assert.Equal("192.168.1.13", store.Load<LgTv>(StoreKeys.Tv)?.Host);

        // Sonraki denetim formsuz: istek bir kerelikti (kod yeniden gönderilmez).
        services.AndroidHosts.Add("192.168.1.13");
        await controller.ReinstallTvAppAsync();
        Assert.Null(services.AndroidWirelessRequests.Last());
    }

    [Fact]
    public async Task WirelessFormFindsThePortOrPairsAndAsksForIt()
    {
        var services = new FakeServices();
        services.Bundled[TvBrand.AndroidTv] = new BundledTvApp("couchsubs-androidtv_0.9.129.apk", "0.9.129");
        var controller = AppControllerTests.Make(services, new MemoryStore());
        await controller.PairAsync(new LgTv("TCL 65C8L", "192.168.1.13", TvBrand.AndroidTv));

        // Port ağda bulunamadı, kod var: yalnız eşlenir, port istenir (kurulum başlamaz).
        Assert.Equal(AndroidWireless.PairedNeedPortMessage,
            await controller.InstallAndroidTvWirelessAsync("192.168.1.13", "192.168.1.13:37099", "482913"));
        Assert.Equal([("192.168.1.13", 37099, "482913")], services.AndroidPairings);
        Assert.Empty(services.AndroidWirelessRequests);

        // Eşleme olmadı: eşleme metni.
        services.PairingFails = true;
        Assert.Equal(TvAppMessages.PairingFailedMessage,
            await controller.InstallAndroidTvWirelessAsync("192.168.1.13", "192.168.1.13:37099", "111111"));

        // mDNS portu buldu: kurulum o portla başlar.
        services.WirelessPorts.Enqueue(41234);
        Assert.Null(await controller.InstallAndroidTvWirelessAsync("192.168.1.13", "", ""));
        Assert.Equal(new AndroidWireless("192.168.1.13", 41234), services.AndroidWirelessRequests.Last());
        Assert.Equal(new TvAppState(TvAppKind.UpToDate, "0.9.129"), controller.TvApp);
    }
}
