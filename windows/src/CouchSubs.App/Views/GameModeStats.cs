// SPDX-License-Identifier: AGPL-3.0-only

using System.Globalization;
using System.Text;

namespace CouchSubs.App.Views;

/// <summary>
/// Fork: oyun modunun kare istatistikleri. Her gösterilen karede adım süreleri (yükleme, büyütme, katman/bulanık,
/// gösterme) toplanır; yarım saniyede bir ekrandaki FPS göstergesine, 10 sn'de bir günlüğe özetlenir. Takılmanın hangi
/// adımda olduğu böylece görülür (2026-11-29: kare başına 40 ms vardı, adımı belli değildi).
/// </summary>
internal sealed class GameModeStats
{
    private readonly struct Window
    {
        public long Shown { get; init; }
        public long Arrived { get; init; }
        public double Upload { get; init; }
        public double Scale { get; init; }
        public double Compose { get; init; }
        public double Present { get; init; }
        public double Worst { get; init; }
        public long Overlays { get; init; }
        public double OverlayMs { get; init; }
    }

    private long shown, arrived, overlays;
    private double upload, scale, compose, present, worst, overlayMs;

    /// <summary>Gösterilen bir karenin adım süreleri (ms).</summary>
    public void Frame(double uploadMs, double scaleMs, double composeMs, double presentMs)
    {
        shown++;
        upload += uploadMs;
        scale += scaleMs;
        compose += composeMs;
        present += presentMs;
        worst = Math.Max(worst, uploadMs + scaleMs + composeMs + presentMs);
    }

    /// <summary>PS5'ten gelen kareler (VideoFrameBuffer sürümündeki artış).</summary>
    public void Arrived(long count) => arrived += Math.Max(0, count);

    /// <summary>Altyazı katmanının yeniden yüklenmesi (tam ekran doku).</summary>
    public void Overlay(double ms)
    {
        overlays++;
        overlayMs += ms;
    }

    private Window Take()
    {
        var window = new Window
        {
            Shown = shown, Arrived = arrived, Upload = upload, Scale = scale, Compose = compose, Present = present,
            Worst = worst, Overlays = overlays, OverlayMs = overlayMs,
        };
        shown = arrived = overlays = 0;
        upload = scale = compose = present = worst = overlayMs = 0;
        return window;
    }

    private static string F(double value) => value.ToString("0.0", CultureInfo.InvariantCulture);

    /// <summary>Göstergenin satırları (ASCII: piksel yazı tipi Türkçe harf içermez) ve günlük satırı; sayaç sıfırlanır.</summary>
    public (string[] Lines, string Log) Summarize(double seconds, bool superResolution)
    {
        var w = Take();
        seconds = Math.Max(0.001, seconds);
        double n = Math.Max(1, w.Shown);
        double fps = w.Shown / seconds, input = w.Arrived / seconds;
        double total = (w.Upload + w.Scale + w.Compose + w.Present) / n;
        var lines = new[]
        {
            $"FPS {F(fps)}  PS5 {F(input)}",
            $"KARE {F(total)} MS  EN COK {F(w.Worst)}",
            $"YUKLE {F(w.Upload / n)}  BUYUT {F(w.Scale / n)}{(superResolution ? " RTX" : "")}",
            $"KATMAN {F(w.Compose / n)}  GOSTER {F(w.Present / n)}",
            $"ALTYAZI {F(w.Overlays / seconds)}/SN  {F(w.Overlays > 0 ? w.OverlayMs / w.Overlays : 0)} MS",
        };
        var log = $"oyun modu: {F(fps)} kare/sn gösterildi, PS5'ten {F(input)} geldi; kare başına {F(total)} ms (en çok {F(w.Worst)}): " +
                  $"yükleme {F(w.Upload / n)}, büyütme {F(w.Scale / n)}{(superResolution ? " (RTX)" : "")}, katman/bulanık {F(w.Compose / n)}, " +
                  $"gösterme {F(w.Present / n)} ms; altyazı katmanı {F(w.Overlays / seconds)} kez/sn, her biri {F(w.Overlays > 0 ? w.OverlayMs / w.Overlays : 0)} ms";
        return (lines, log);
    }
}

/// <summary>
/// Fork: FPS göstergesinin 5x7 piksel yazı tipi (A-Z, 0-9, birkaç işaret). Yazı ön çarpımlı BGRA'ya, yarı saydam koyu
/// zeminli bir kutuya çizilir; kutu oyun ekranının sol üstüne basılır (sol üst köşeden <see cref="Margin"/> içeride).
/// </summary>
internal static class PixelFont
{
    public const int Margin = 16;
    private const int GlyphWidth = 5, GlyphHeight = 7;

    // Her karakter 7 satır; satır başına 5 bit (soldan sağa).
    private static readonly Dictionary<char, byte[]> Glyphs = new()
    {
        ['0'] = [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E], ['1'] = [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
        ['2'] = [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F], ['3'] = [0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E],
        ['4'] = [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02], ['5'] = [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
        ['6'] = [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E], ['7'] = [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
        ['8'] = [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E], ['9'] = [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
        ['A'] = [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11], ['B'] = [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E],
        ['C'] = [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E], ['D'] = [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C],
        ['E'] = [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F], ['F'] = [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10],
        ['G'] = [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F], ['H'] = [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
        ['I'] = [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E], ['J'] = [0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C],
        ['K'] = [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11], ['L'] = [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
        ['M'] = [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11], ['N'] = [0x11, 0x11, 0x19, 0x15, 0x13, 0x11, 0x11],
        ['O'] = [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E], ['P'] = [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
        ['Q'] = [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D], ['R'] = [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
        ['S'] = [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E], ['T'] = [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
        ['U'] = [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E], ['V'] = [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04],
        ['W'] = [0x11, 0x11, 0x11, 0x15, 0x15, 0x15, 0x0A], ['X'] = [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11],
        ['Y'] = [0x11, 0x11, 0x11, 0x0A, 0x04, 0x04, 0x04], ['Z'] = [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F],
        ['.'] = [0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C], [':'] = [0x00, 0x0C, 0x0C, 0x00, 0x0C, 0x0C, 0x00],
        ['/'] = [0x01, 0x01, 0x02, 0x04, 0x08, 0x10, 0x10], ['-'] = [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
        ['%'] = [0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03], [' '] = [0, 0, 0, 0, 0, 0, 0],
    };

    /// <summary>
    /// Satırları <paramref name="width"/> x <paramref name="height"/> boyutlu, ön çarpımlı BGRA tampona çizer (geri kalanı
    /// saydam). <paramref name="scale"/>: her yazı pikselinin ekran pikseli (2-4). Sığmayan kısım kesilir.
    /// </summary>
    public static void Draw(byte[] target, int width, int height, IReadOnlyList<string> lines, int scale)
    {
        Array.Clear(target);
        if (lines.Count == 0) return;
        int pad = 4 * scale, advance = (GlyphWidth + 1) * scale, lineHeight = (GlyphHeight + 3) * scale;
        var columns = lines.Max(line => line.Length);
        int boxWidth = Math.Min(width - Margin, Margin + pad + (columns * advance) + pad);
        int boxHeight = Math.Min(height - Margin, Margin + pad + (lines.Count * lineHeight) + pad - (3 * scale));
        // Zemin: siyah, %62 opak (ön çarpımlı: renk 0, alfa 158).
        for (var y = Margin; y < boxHeight; y++)
            for (var x = Margin; x < boxWidth; x++)
                target[(((y * width) + x) * 4) + 3] = 158;
        for (var row = 0; row < lines.Count; row++)
        {
            var text = lines[row].ToUpperInvariant();
            int top = Margin + pad + (row * lineHeight);
            // İlk satır (FPS) yeşil-sarı, ötekiler beyaz.
            byte r = row == 0 ? (byte)0xC8 : (byte)0xFF, g = 0xFF, b = row == 0 ? (byte)0x5A : (byte)0xFF;
            for (var i = 0; i < text.Length; i++)
            {
                if (!Glyphs.TryGetValue(text[i], out var glyph)) continue;
                int left = Margin + pad + (i * advance);
                for (var gy = 0; gy < GlyphHeight; gy++)
                    for (var gx = 0; gx < GlyphWidth; gx++)
                    {
                        if ((glyph[gy] & (0x10 >> gx)) == 0) continue;
                        for (var sy = 0; sy < scale; sy++)
                            for (var sx = 0; sx < scale; sx++)
                            {
                                int x = left + (gx * scale) + sx, y = top + (gy * scale) + sy;
                                if (x >= width || y >= height) continue;
                                var at = ((y * width) + x) * 4;
                                target[at] = b;
                                target[at + 1] = g;
                                target[at + 2] = r;
                                target[at + 3] = 0xFF;
                            }
                    }
            }
        }
    }

    /// <summary>Göstergenin tampon boyu (satır sayısı ve en uzun satıra göre, kenar payı dahil).</summary>
    public static (int Width, int Height) Size(int columns, int rows, int scale) =>
        (Margin + (8 * scale) + (columns * (GlyphWidth + 1) * scale), Margin + (8 * scale) + (rows * (GlyphHeight + 3) * scale));

    /// <summary>Testler için: karakter yazı tipinde var mı.</summary>
    internal static bool Has(char c) => Glyphs.ContainsKey(char.ToUpperInvariant(c));

    internal static string Ascii(string text)
    {
        var builder = new StringBuilder(text.Length);
        foreach (var c in text.ToUpperInvariant())
            builder.Append(c switch { 'Ç' => 'C', 'Ğ' => 'G', 'İ' => 'I', 'Ö' => 'O', 'Ş' => 'S', 'Ü' => 'U', _ => c });
        return builder.ToString();
    }
}
