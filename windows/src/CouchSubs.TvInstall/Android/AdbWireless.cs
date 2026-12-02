// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.TvInstall.Android;

/// <summary>Kablosuz hata ayıklamada eşleme penceresinin portu ve TV'nin gösterdiği 6 haneli kod (tek kullanımlık).</summary>
public sealed record AdbPairingCode(int Port, string Code);

/// <summary>
/// Android 11 ve sonrasının "Kablosuz hata ayıklama"sı (GitHub #478, #1433). Yeni Android TV ve Google TV'lerde eski ADB
/// portu 5555 kapalıdır; TV her açılışta rastgele bir bağlantı portu kullanır ve bilgisayarı bir kez eşleme koduyla tanır.
/// Bir kez eşleşen TV'nin son bağlantı portu burada saklanır (anahtar klasöründe <c>wireless.json</c>; yalnız adres ve port,
/// gizli bilgi yok): sonraki kurulumda ve bekçinin açmasında 5555 kapalıysa bu port denenir, kod sorulmaz. TV yeniden
/// başlayıp portu değişince kullanıcı yeni portu yazar (kod yine gerekmez). Telefonlardaki AdbMode ile aynı kural.
/// </summary>
public static class AdbWireless
{
    private const string FileName = "wireless.json";
    private static readonly object Gate = new();

    /// <summary>"192.168.1.20:41235" → (host, port); port yoksa <paramref name="defaultPort"/>. Geçersizse null.</summary>
    public static (string Host, int Port)? ParseAddress(string text, int defaultPort = 0)
    {
        var trimmed = text.Trim();
        if (trimmed.Length == 0) return null;
        var colon = trimmed.LastIndexOf(':');
        if (colon < 0 || trimmed.Count(c => c == ':') != 1)
            return IsHost(trimmed) ? (trimmed, defaultPort) : null;
        var host = trimmed[..colon];
        if (!int.TryParse(trimmed[(colon + 1)..], out var port) || port is <= 0 or > 65535 || !IsHost(host)) return null;
        return (host, port);
    }

    private static bool IsHost(string host) => host.Length > 0 && host.All(c => char.IsAsciiLetterOrDigit(c) || c is '.' or '-');

    /// <summary>Adresteki port bırakılır (kablosuz hata ayıklamanın portu farklıdır, TV'den yazılır).</summary>
    public static string HostOnly(string address) => ParseAddress(address) is { } parsed ? parsed.Host : address.Trim();

    /// <summary>Bu TV'nin son çalışan kablosuz hata ayıklama portu (yoksa null).</summary>
    public static int? RememberedPort(string keyDirectory, string host)
    {
        lock (Gate)
        {
            return Read(keyDirectory).TryGetValue(host, out var port) ? port : null;
        }
    }

    /// <summary>Kurulum bu portta başarılı oldu; 5555 ise kayıt silinir.</summary>
    public static void Remember(string keyDirectory, string host, int port)
    {
        lock (Gate)
        {
            var ports = Read(keyDirectory);
            if (port == AndroidTvInstaller.DefaultPort) { if (!ports.Remove(host)) return; }
            else if (ports.TryGetValue(host, out var known) && known == port) return;
            else ports[host] = port;
            try
            {
                Directory.CreateDirectory(keyDirectory);
                var path = Path.Combine(keyDirectory, FileName);
                var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
                File.WriteAllText(temporary, JsonSerializer.Serialize(ports, AdbWirelessJson.Default.DictionaryStringInt32));
                File.Move(temporary, path, overwrite: true);
            }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException) { /* kayıt olmasa da kurulum tamam */ }
        }
    }

    private static Dictionary<string, int> Read(string keyDirectory)
    {
        try
        {
            var path = Path.Combine(keyDirectory, FileName);
            if (!File.Exists(path)) return [];
            return JsonSerializer.Deserialize(File.ReadAllText(path), AdbWirelessJson.Default.DictionaryStringInt32) ?? [];
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or JsonException)
        {
            return [];
        }
    }

    /// <summary>
    /// TV'ye hangi portla bağlanılacağı: 5555 açıksa o; değilse bu TV'nin hatırlanan kablosuz hata ayıklama portu yanıt
    /// veriyorsa o; ikisi de değilse 5555 (çağıran "hata ayıklama kapalı" der).
    /// </summary>
    public static async Task<int> PortForAsync(string host, string keyDirectory, TimeSpan? timeout = null)
    {
        if (await AndroidTvInstaller.IsReachableAsync(host, AndroidTvInstaller.DefaultPort, timeout)) return AndroidTvInstaller.DefaultPort;
        if (RememberedPort(keyDirectory, host) is { } port && await AndroidTvInstaller.IsReachableAsync(host, port, timeout)) return port;
        return AndroidTvInstaller.DefaultPort;
    }

    /// <summary>
    /// Yalnız eşleme (#1433): formda bağlantı portu yok ve ağda bulunamadı. Kod tek kullanımlık olduğu için eşleme yine de
    /// yapılır, sonra kullanıcıdan yalnız port istenir (kod bir daha gerekmez). Kod ve anahtar günlüğe yazılmaz.
    /// </summary>
    public static async Task PairOnlyAsync(string host, AdbPairingCode code, string keyDirectory, Action<string>? log,
        CancellationToken cancellationToken = default)
    {
        log?.Invoke($"--- Android TV eşlemesi (bağlantı portu bilinmiyor): TV {host}, eşleme portu {code.Port}");
        using var key = AndroidTvInstaller.LoadOrCreateKey(keyDirectory);
        try
        {
            await AdbPairing.PairAsync(host, code.Port, code.Code, key, cancellationToken);
        }
        catch (Exception error) when (error is not OperationCanceledException)
        {
            log?.Invoke($"HATA eşleme: {error.Message}");
            throw;
        }
        log?.Invoke($"Eşleme tamam (port {code.Port}).");
    }

    /// <summary>TV'de hata ayıklama açık mı: 5555 ya da hatırlanan kablosuz hata ayıklama portu yanıt veriyor.</summary>
    public static async Task<bool> IsDebugOnAsync(string host, string keyDirectory, TimeSpan? timeout = null)
    {
        var port = await PortForAsync(host, keyDirectory, timeout);
        return port != AndroidTvInstaller.DefaultPort || await AndroidTvInstaller.IsReachableAsync(host, port, timeout);
    }
}

[System.Text.Json.Serialization.JsonSerializable(typeof(Dictionary<string, int>))]
internal sealed partial class AdbWirelessJson : System.Text.Json.Serialization.JsonSerializerContext;
