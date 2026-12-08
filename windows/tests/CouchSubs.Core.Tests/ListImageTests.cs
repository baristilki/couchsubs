// SPDX-License-Identifier: AGPL-3.0-only

using System.IO.Compression;
using CouchSubs.Core;

namespace CouchSubs.Core.Tests;

/// <summary>
/// #1654: TV, GTA 6 telefonunun liste kartlarında kişi resmi yerine tarayıcının bozuk resim simgesini çiziyordu. Boş,
/// kesik, base64 olmayan, CRC'si bozuk ya da sıfır boyutlu resim TV'ye gönderilmez (TV de aynı ölçütle çizmez); düzgün
/// resim gider. Mac/iPhone ListImageTests.swift ve Android PhoneListCardTest.brokenListImagesAreNotSent ile aynı kurallar.
/// </summary>
public class ListImageTests
{
    /// <summary>4×4 renkli PNG (TV testindeki avatar, scripts/tv-phone-bubbles.test.js).</summary>
    private const string Png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEElEQVR4nGM4YaMBRwzEcQDxwxLBXOwG1wAAAABJRU5ErkJggg==";

    private static string Uri(byte[] bytes) => ButtonIcons.PngDataPrefix + Convert.ToBase64String(bytes);

    [Fact]
    public void BrokenListImagesAreNotSent()
    {
        Assert.True(ButtonIcons.IsPngDataUri(Png));
        var bytes = Convert.FromBase64String(Png[ButtonIcons.PngDataPrefix.Length..]);
        var badCrc = (byte[])bytes.Clone();
        badCrc[^20] ^= 1;
        var zeroWidth = ButtonIcons.Png(new Frame([], 0, 4, 0));
        string?[] bad =
        [
            null, "", "data:image/png;base64,", "data:image/png;base64,AA", Png[..^8], Png.Replace("data:image/png", "data:image/jpeg"),
            Png.Replace("iVBOR", "iV\nBOR"), Png + "AAAA", Uri(bytes[..^12]), Uri(badCrc), Uri(zeroWidth),
            ButtonIcons.PngDataPrefix + "iVBORw0KGgo" + new string('A', 89),
        ];
        foreach (var image in bad)
        {
            Assert.False(ButtonIcons.IsPngDataUri(image), "geçersiz resim geçerli sayıldı: " + image);
            var json = SubtitleServer.RowJson(new ScreenPhoneCard.ListRow("Lucia", "NE?!! Hâlâ...") { Avatar = image, Badge = image });
            Assert.False(json.ContainsKey("avatar"), "geçersiz avatar gönderildi: " + image);
            Assert.False(json.ContainsKey("badge"), "geçersiz rozet gönderildi: " + image);
        }
        var good = SubtitleServer.RowJson(new ScreenPhoneCard.ListRow("Lucia", "NE?!! Hâlâ...") { Avatar = Png, Badge = Png });
        Assert.Equal(Png, good["avatar"]);
        Assert.Equal(Png, good["badge"]);
    }

    /// <summary>Kesilen avatar eksiksiz PNG: IDAT açılınca 48×24 RGBA nokta, renk doğru; boş kutu resim vermez.</summary>
    [Fact]
    public void CutAvatarDecodes()
    {
        var image = TextPainter.PortraitImage(new TextBox(0, 0, 1, 1), 200, 100, (x, _) => x < 100 ? (128, 64, 32) : (10, 20, 30),
            PhoneListLook.AvatarMax);
        Assert.True(ButtonIcons.IsPngDataUri(image));
        var png = Convert.FromBase64String(image![ButtonIcons.PngDataPrefix.Length..]);
        static int Read(byte[] b, int at) => (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];
        Assert.Equal((48, 24), (Read(png, 16), Read(png, 20)));
        const int idat = 8 + 12 + 13;
        Assert.Equal("IDAT", System.Text.Encoding.ASCII.GetString(png, idat + 4, 4));
        using var zlib = new ZLibStream(new MemoryStream(png, idat + 8, Read(png, idat)), CompressionMode.Decompress);
        using var raw = new MemoryStream();
        zlib.CopyTo(raw);
        var pixels = raw.ToArray();
        Assert.Equal(24 * ((48 * 4) + 1), pixels.Length);
        Assert.Equal(new byte[] { 128, 64, 32, 255 }, pixels[1..5]);
        Assert.Null(TextPainter.PortraitImage(new TextBox(0.5, 0.5, 0.5, 0.5), 200, 100, (_, _) => (0, 0, 0), PhoneListLook.AvatarMax));
        Assert.True(ButtonIcons.IsPngDataUri(TextPainter.PortraitImage(new TextBox(0.5, 0.5, 0.52, 0.54), 200, 100, (_, _) => (18, 52, 86),
            PhoneListLook.AvatarMax)));
    }
}
