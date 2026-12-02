// SPDX-License-Identifier: AGPL-3.0-only

using System.IO.Compression;
using System.Net;
using System.Text;
using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>"Günlüğü gönder": gzip gövde, istek ve sunucu yanıtları (Mac LogUploadTests ve Android LogUploadTest ile aynı
/// ortak deneme dosyası log-upload.json). Ağ yok: gönderim sahte bir işleyiciyle denenir.</summary>
public class LogUploadTests
{
    public static IEnumerable<object[]> Cases()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("log-upload.json")));
        foreach (var item in fixture.RootElement.EnumerateArray())
            yield return [item.GetProperty("status").GetInt32(), item.GetProperty("body").GetString()!, item.GetProperty("expected").GetString()!];
    }

    private static string Label(LogUploadOutcome outcome) => outcome.Status switch
    {
        LogUploadStatus.Sent => $"sent:{outcome.Code}",
        LogUploadStatus.RateLimited => "rate_limited",
        LogUploadStatus.TooLarge => "too_large",
        _ => "failed",
    };

    [Theory]
    [MemberData(nameof(Cases))]
    public void SharedResponseCases(int status, string body, string expected) => Assert.Equal(expected, Label(LogUpload.Outcome(status, body)));

    [Fact]
    public void CompressesToGzipThatOpensBack()
    {
        var text = "[10:00] PS5 bağlandı 192.168.1.20\n" + string.Concat(Enumerable.Repeat("altyazı satırı\n", 2000));
        var body = LogUpload.Compress(text);
        Assert.Equal(new byte[] { 0x1f, 0x8b, 8 }, body[..3]);
        Assert.True(body.Length < Encoding.UTF8.GetByteCount(text) / 5);
        using var gzip = new GZipStream(new MemoryStream(body), CompressionMode.Decompress);
        using var reader = new StreamReader(gzip, Encoding.UTF8);
        Assert.Equal(text, reader.ReadToEnd());
    }

    [Fact]
    public void RequestIsGzipPostWithPlatform()
    {
        var body = LogUpload.Compress("günlük");
        using var request = LogUpload.Request(body, "windows", "0.1.0-beta.112", LogUpload.DefaultEndpoint);
        Assert.Equal(HttpMethod.Post, request.Method);
        Assert.Equal(LogUpload.DefaultEndpoint, request.RequestUri);
        Assert.Equal("application/gzip", request.Content!.Headers.ContentType!.MediaType);
        Assert.Equal("windows", request.Headers.GetValues("X-CouchSubs-Platform").Single());
        Assert.Equal("0.1.0-beta.112", request.Headers.GetValues("X-CouchSubs-Version").Single());
        Assert.Null(request.Headers.Authorization);
    }

    private sealed class FakeHandler(Func<HttpRequestMessage, HttpResponseMessage> reply) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(reply(request));
    }

    [Fact]
    public async Task SendUsesHandlerAndMapsResult()
    {
        byte[]? sent = null;
        using var ok = new FakeHandler(request =>
        {
            sent = request.Content!.ReadAsByteArrayAsync().Result;
            return new HttpResponseMessage(HttpStatusCode.Created) { Content = new StringContent("{\"code\":\"CS-7F3K9Q\"}") };
        });
        var outcome = await LogUpload.SendAsync("günlük", "windows", "1.0", LogUpload.DefaultEndpoint, ok);
        Assert.Equal(new LogUploadOutcome(LogUploadStatus.Sent, "CS-7F3K9Q"), outcome);
        Assert.Equal(new byte[] { 0x1f, 0x8b }, sent![..2]);

        using var offline = new FakeHandler(_ => throw new HttpRequestException("ağ yok"));
        Assert.Equal(LogUploadStatus.Failed, (await LogUpload.SendAsync("günlük", "windows", "1.0", LogUpload.DefaultEndpoint, offline)).Status);
    }

    [Fact]
    public void CombinedTextIsMasked()
    {
        var source = PackFixtures.TemporaryDirectory();
        File.WriteAllText(Path.Combine(source, "remoteplay.log"), "RP-RegistKey: 0a1b2c3d4e5f6a7b\nAuthorization: DeepL-Auth-Key abc:fx\n192.168.1.20 bağlandı");
        var text = LogShare.Combined(source, "CouchSubs 1.0, Windows", DateTime.Now);
        Assert.StartsWith("CouchSubs 1.0, Windows\n\n===== remoteplay.log =====\n\nRP-RegistKey: ***\nAuthorization: ***\n192.168.1.20 bağlandı\n", text);
        Assert.DoesNotContain("0a1b2c3d", text);
    }
}
