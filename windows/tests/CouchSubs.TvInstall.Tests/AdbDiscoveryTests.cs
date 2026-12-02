// SPDX-License-Identifier: AGPL-3.0-only

using System.Net;
using System.Net.Sockets;
using System.Runtime.CompilerServices;
using System.Text.Json;
using CouchSubs.TvInstall.Android;

namespace CouchSubs.TvInstall.Tests;

/// <summary>
/// Kablosuz hata ayıklamanın bağlantı portu mDNS ile (#1433): formda yalnız IP yazılınca port TV'nin duyurusundan doldurulur.
/// Ortak deneme dosyası (core/Tests/CouchSubsCoreTests/Fixtures/adb-mdns.json) Mac/iPhone ve Android'le aynı.
/// </summary>
public class AdbDiscoveryTests
{
    private static JsonElement Fixture([CallerFilePath] string source = "") =>
        JsonDocument.Parse(File.ReadAllText(Path.GetFullPath(Path.Combine(Path.GetDirectoryName(source)!, "..", "..", "..",
            "core", "Tests", "CouchSubsCoreTests", "Fixtures", "adb-mdns.json")))).RootElement;

    [Fact]
    public void SharedMdnsCases()
    {
        var fixture = Fixture();
        Assert.Equal(fixture.GetProperty("query").GetString(), Convert.ToHexString(AdbDiscovery.Query()).ToLowerInvariant());
        foreach (var item in fixture.GetProperty("cases").EnumerateArray())
        {
            var packet = Convert.FromHexString(item.GetProperty("packet").GetString()!);
            var expected = item.GetProperty("port").ValueKind == JsonValueKind.Null ? (int?)null : item.GetProperty("port").GetInt32();
            Assert.True(expected == AdbDiscovery.ConnectPort(packet, item.GetProperty("source").GetString()!, item.GetProperty("host").GetString()!),
                item.GetProperty("name").GetString());
        }
    }

    [Fact]
    public async Task PortIsFilledFromAFakeResponder()
    {
        // Sahte TV: sorguyu alınca ortak deneme dosyasındaki ilk yanıtı (port 41234) geri yollar.
        var answer = Convert.FromHexString(Fixture().GetProperty("cases")[0].GetProperty("packet").GetString()!);
        using var tv = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        var tvEndpoint = (IPEndPoint)tv.Client.LocalEndPoint!;
        var responder = Task.Run(async () =>
        {
            var query = await tv.ReceiveAsync();
            Assert.Equal(AdbDiscovery.Query(), query.Buffer);
            await tv.SendAsync(answer, query.RemoteEndPoint);
        });
        // Yanıt 127.0.0.1'den gelir; paketteki A kaydı 192.168.1.13 olsa da kaynak bu TV.
        var port = await AdbDiscovery.FindConnectPortAsync("127.0.0.1", TimeSpan.FromSeconds(3), [tvEndpoint]);
        await responder;
        Assert.Equal(41234, port);
    }

    [Fact]
    public async Task SilentNetworkGivesNoPort()
    {
        using var silent = new UdpClient(new IPEndPoint(IPAddress.Loopback, 0));
        var port = await AdbDiscovery.FindConnectPortAsync("127.0.0.1", TimeSpan.FromMilliseconds(600), [(IPEndPoint)silent.Client.LocalEndPoint!]);
        Assert.Null(port);
    }
}
