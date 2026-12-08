// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.RemotePlay.Tests;

/// <summary>PS4 desteği: aramada tür ve sistem yazılımından hedef, kayıtta ve oturumda doğru hedef; PS5 kaydı değişmez
/// (Mac/iPhone ConsoleKindTests, Android ConsoleKindTest ile aynı durumlar).</summary>
public class ConsoleKindTests
{
    /// <summary>Keşif yanıtındaki system-version'dan hedef (chiaki_discovery_host_system_version_target ile aynı eşleme).</summary>
    [Theory]
    [InlineData("07020001", ConsoleTarget.Ps4V9)]  // 7.02
    [InlineData("07550001", ConsoleTarget.Ps4V9)]  // 7.55
    [InlineData("08000001", ConsoleTarget.Ps4V10)] // 8.00
    [InlineData("08520001", ConsoleTarget.Ps4V10)] // 8.52
    [InlineData("12020001", ConsoleTarget.Ps4V10)] // 12.02
    [InlineData("06720001", ConsoleTarget.Ps4V8)]  // 6.72
    [InlineData(null, ConsoleTarget.Ps4V10)]
    [InlineData("abc", ConsoleTarget.Ps4V10)]
    public void Ps4TargetFollowsSystemVersion(string? version, int expected) =>
        Assert.Equal(expected, ConsoleTarget.From(ConsoleKind.PS4, version));

    /// <summary>PS5 (sürümü ne olursa olsun) uygulamanın hep kullandığı hedefte kalır.</summary>
    [Theory]
    [InlineData("08050001")]
    [InlineData("10400001")]
    [InlineData(null)]
    public void Ps5AlwaysUsesTheSameTarget(string? version) =>
        Assert.Equal(ConsoleTarget.Ps5V1, ConsoleTarget.From(ConsoleKind.PS5, version));

    [Fact]
    public void TargetsMatchChiakiAndMapToKinds()
    {
        Assert.Equal(800, ConsoleTarget.Ps4V8);
        Assert.Equal(900, ConsoleTarget.Ps4V9);
        Assert.Equal(1000, ConsoleTarget.Ps4V10);
        Assert.Equal(1_000_100, ConsoleTarget.Ps5V1);
        Assert.Equal(ConsoleKind.PS4, ConsoleTarget.KindOf(ConsoleTarget.Ps4V9));
        Assert.Equal(ConsoleKind.PS5, ConsoleTarget.KindOf(ConsoleTarget.Ps5V1));
        Assert.Equal(1, ConsoleTarget.NativeMask([ConsoleKind.PS5]));
        Assert.Equal(2, ConsoleTarget.NativeMask([ConsoleKind.PS4]));
        Assert.Equal(3, ConsoleTarget.NativeMask(ConsoleTarget.All));
    }

    /// <summary>PS4 desteğinden önceki kayıt (hedefsiz) PS5'tir; saklanan eski JSON aynen okunur.</summary>
    [Fact]
    public void OldRecordIsAPs5()
    {
        const string old = """{"Host":"192.168.1.20","Name":"PS5-A","RegistKey":"MDEyM2FiY2Q=","Morning":"AAAAAAAAAAAAAAAAAAAAAA=="}""";
        var console = JsonSerializer.Deserialize<RegisteredConsole>(old)!;
        Assert.Null(console.Target);
        Assert.Equal(ConsoleKind.PS5, console.Kind);
        Assert.Equal(ConsoleTarget.Ps5V1, console.ConsoleTargetValue);
        Assert.Equal(ConsoleKind.PS5, new ConsoleInfo("h", "n", true).Kind);
    }

    /// <summary>PS4 kaydı hedefini taşır; adres değişince ya da ad güncellenince hedef korunur.</summary>
    [Fact]
    public void Ps4RecordKeepsItsTarget()
    {
        var ps4 = new RegisteredConsole("192.168.1.30", "PS4-123", "0123abcd"u8.ToArray(), new byte[16], "AABBCCDDEEFF", ConsoleTarget.Ps4V10);
        Assert.Equal(ConsoleKind.PS4, ps4.Kind);
        Assert.Equal(ConsoleTarget.Ps4V10, ps4.WithHost("192.168.1.31").Target);
        var moved = new ConsoleInfo("192.168.1.31", "Salon PS4", true, HostId: "AABBCCDDEEFF", Target: ConsoleTarget.Ps4V10);
        var updated = ConsoleIdentity.Updated(ps4, moved)!;
        Assert.Equal(ConsoleTarget.Ps4V10, updated.Target);
        Assert.Equal("PS4 yeni adreste bulundu: 192.168.1.30 → 192.168.1.31 (host-id ile); PS4'ün adı değişmiş: PS4-123 → Salon PS4",
                     ConsoleIdentity.ChangeLine(ps4, updated));
        var roundTrip = JsonSerializer.Deserialize<RegisteredConsole>(JsonSerializer.Serialize(ps4))!;
        Assert.Equal(ConsoleTarget.Ps4V10, roundTrip.Target);
        Assert.Equal(ConsoleKind.PS4, roundTrip.Kind);
    }

    /// <summary>Türü farklı yanıt kayıtlı konsol sayılmaz (kimliksiz eski kayıtta aynı adlı PS5 ile PS4 karışmaz).</summary>
    [Fact]
    public void OtherKindIsNotTheRegisteredConsole()
    {
        var ps5 = new RegisteredConsole("192.168.1.20", "Salon", [], []);
        var ps4Reply = new ConsoleInfo("192.168.1.20", "Salon", true, Target: ConsoleTarget.Ps4V10);
        var ps5Reply = new ConsoleInfo("192.168.1.20", "Salon", true, Target: ConsoleTarget.Ps5V1);
        Assert.False(ConsoleIdentity.IsRegistered(ps4Reply, ps5));
        Assert.True(ConsoleIdentity.IsRegistered(ps5Reply, ps5));
        Assert.Equal(ps5Reply, ConsoleIdentity.PickMoved([ps4Reply, ps5Reply], ps5));
    }

    /// <summary>Kayıtlı PS4 yalnız PS4 yanıtıyla bulunur.</summary>
    [Fact]
    public void FinderFindsOnlyTheRegisteredKind()
    {
        var ps4 = new RegisteredConsole("192.168.1.30", "PS4-123", [], [], "AABBCCDDEEFF", ConsoleTarget.Ps4V9);
        var other = new ConsoleInfo("192.168.1.30", "PS4-123", true, Target: ConsoleTarget.Ps5V1);
        var mine = new ConsoleInfo("192.168.1.30", "PS4-123", true, HostId: "AABBCCDDEEFF", Target: ConsoleTarget.Ps4V10);
        Assert.Null(new ConsoleFinder(ps4, _ => [other]).Locate(sweep: false).Info);
        Assert.Equal(mine, new ConsoleFinder(ps4, _ => [mine]).Locate(sweep: false).Info);
    }

    /// <summary>Durum metinleri kayıtlı konsolun adıyla: PS4'te ad ve Türkçe ekleri uyarlanır, PS5'te metin değişmez (#1648).</summary>
    [Fact]
    public void StatusTextsNameTheRegisteredKind()
    {
        const string text = "PS5'e bağlanılıyor… PS5'in açık olduğundan emin ol, PS5'i yeniden başlat; PS5'teki ayar.";
        Assert.Equal(text, ConsoleNames.Named(ConsoleKind.PS5, text));
        Assert.Equal("PS4'e bağlanılıyor… PS4'ün açık olduğundan emin ol, PS4'ü yeniden başlat; PS4'teki ayar.",
            ConsoleNames.Named(ConsoleKind.PS4, text));
        Assert.Equal("Can't reach the PS4. It will reconnect when the PS4 is back.",
            ConsoleNames.Named(ConsoleKind.PS4, "Can't reach the PS5. It will reconnect when the PS5 is back."));
        Assert.Equal("PS4", ConsoleNames.Title(ConsoleKind.PS4));
        Assert.Equal("PS5", ConsoleNames.Title(ConsoleKind.PS5));
    }
}
