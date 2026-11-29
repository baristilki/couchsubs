// SPDX-License-Identifier: AGPL-3.0-only

using System.IO;
using System.Runtime.InteropServices;
using CouchSubs.App.Views;
using CouchSubs.Core;

namespace CouchSubs.App.Services;

/// <summary>
/// Fork: oyun modunun ölçümü (PS5 gerekmez): <c>CouchSubs.exe --olc-oyun-modu &lt;saniye&gt; &lt;sonuç.txt&gt; [rtx 0|1]
/// [altyazı/sn]</c>. Birincil ekranda oyun modu açılır, 60 kare/sn 1080p yapay görüntü verilir; istenirse altyazı katmanı
/// saniyede N kez yenilenir (tam ekran katman). Oyun modunun 10 sn'lik adım süreleri ve özet dosyaya yazılır.
/// Takılmanın hangi adımda olduğu (yükleme, RTX büyütme, katman, gösterme) gerçek oyun olmadan görülür.
/// </summary>
internal static class GameModeBench
{
    public static int Run(string secondsText, string output, string? superResolutionText, string? overlayRateText,
                          string? ocrRateText = null)
    {
        var ocrRate = double.TryParse(ocrRateText, System.Globalization.CultureInfo.InvariantCulture, out var o) ? Math.Clamp(o, 0, 30) : 0;
        var seconds = int.TryParse(secondsText, out var s) ? Math.Clamp(s, 5, 120) : 20;
        var superResolution = superResolutionText != "0";
        var overlayRate = double.TryParse(overlayRateText, System.Globalization.CultureInfo.InvariantCulture, out var r) ? Math.Clamp(r, 0, 60) : 0;
        var lines = new List<string>
        {
            $"oyun modu ölçümü: {seconds} sn, 1920x1080 60 kare/sn yapay görüntü, RTX {(superResolution ? "açık" : "kapalı")}, " +
            $"altyazı katmanı {overlayRate:0.#}/sn, gelişmiş okuma {ocrRate:0.#}/sn",
        };
        var frames = new VideoFrameBuffer();
        int width = GetSystemMetrics(0), height = GetSystemMetrics(1);
        lines.Add($"ekran: {width}x{height}");
        var closed = new ManualResetEventSlim();
        var mode = GameModeWindow.Open(frames, new Vortice.RawRect(0, 0, width, height), () => superResolution,
            line => { lock (lines) lines.Add(line); }, closed.Set, showFps: true,
            sharpness: () => int.TryParse(Environment.GetEnvironmentVariable("COUCHSUBS_BENCH_SHARPEN"), out var level) ? level : 2);
        var stop = new CancellationTokenSource();
        var writer = new Thread(() => WriteFrames(frames, stop.Token)) { IsBackground = true, Priority = ThreadPriority.AboveNormal };
        writer.Start();
        Thread? overlays = null;
        if (overlayRate > 0)
        {
            // COUCHSUBS_BENCH_WINDOW=layered|cloaked: katman gerçekteki gibi tam ekran bir WPF penceresinden çizilir.
            var kind = Environment.GetEnvironmentVariable("COUCHSUBS_BENCH_WINDOW");
            lock (lines) lines.Add($"katman kaynağı: {kind ?? "doğrudan"}");
            overlays = kind is "layered" or "cloaked"
                ? new Thread(() => WindowOverlays(mode, width, height, overlayRate, kind == "cloaked", stop.Token))
                : new Thread(() => WriteOverlays(mode, width, height, overlayRate, stop.Token));
            overlays.IsBackground = true;
            if (kind is "layered" or "cloaked") overlays.SetApartmentState(ApartmentState.STA);
            overlays.Start();
        }
        Thread? reading = null, readingFull = null;
        if (ocrRate > 0)
        {
            reading = new Thread(() => ReadText(ocrRate, lines, stop.Token, 1400, 220)) { IsBackground = true };
            reading.Start();
            // COUCHSUBS_BENCH_FULL_OCR=N: ekran yazısı gibi bütün kare (1920x1080) saniyede N kez de okunur.
            if (double.TryParse(Environment.GetEnvironmentVariable("COUCHSUBS_BENCH_FULL_OCR"), System.Globalization.CultureInfo.InvariantCulture,
                    out var full) && full > 0)
            {
                readingFull = new Thread(() => ReadText(full, lines, stop.Token, 1920, 1080)) { IsBackground = true };
                readingFull.Start();
            }
        }
        closed.Wait(TimeSpan.FromSeconds(seconds + 1));
        stop.Cancel();
        mode.Dispose();
        closed.Wait(TimeSpan.FromSeconds(5));
        writer.Join(2000);
        overlays?.Join(2000);
        reading?.Join(5000);
        readingFull?.Join(5000);
        lock (lines) File.WriteAllLines(output, lines);
        return 0;
    }

    /// <summary>60 kare/sn, her karede değişen desen (dört hazır kare dönüşümlü; kopyalama gerçekteki gibi).</summary>
    private static unsafe void WriteFrames(VideoFrameBuffer frames, CancellationToken stop)
    {
        const int w = 1920, h = 1080;
        var patterns = new byte[4][];
        for (var p = 0; p < patterns.Length; p++)
        {
            var data = patterns[p] = new byte[w * h * 4];
            for (var y = 0; y < h; y++)
                for (var x = 0; x < w; x++)
                {
                    var at = ((y * w) + x) * 4;
                    data[at] = (byte)((x + (p * 40)) & 0xFF);
                    data[at + 1] = (byte)((y + (p * 25)) & 0xFF);
                    data[at + 2] = (byte)(((x ^ y) + (p * 60)) & 0xFF);
                    data[at + 3] = 0xFF;
                }
        }
        var clock = System.Diagnostics.Stopwatch.StartNew();
        long index = 0;
        // COUCHSUBS_BENCH_BURST=1: kareler ikişer gelir (33 ms'de bir çift; HEVC'de ağdan böyle geliyor).
        var burst = Environment.GetEnvironmentVariable("COUCHSUBS_BENCH_BURST") == "1";
        while (!stop.IsCancellationRequested)
        {
            var due = (burst ? index / 2 * 2 : index) * 1000.0 / 60;
            var wait = due - clock.Elapsed.TotalMilliseconds;
            if (wait > 1) Thread.Sleep((int)wait);
            fixed (byte* pixels = patterns[index % patterns.Length])
                frames.Write((nint)pixels, w, h, w * 4);
            index++;
        }
    }

    /// <summary>Altyazı katmanı: tam ekran, alt kısımda yarı saydam kutu (gerçekteki gibi her seferinde yeni dizi).</summary>
    private static void WriteOverlays(GameModeWindow mode, int width, int height, double rate, CancellationToken stop)
    {
        var interval = (int)(1000 / rate);
        var turn = 0;
        while (!stop.IsCancellationRequested)
        {
            var pixels = new byte[width * height * 4];
            int top = (int)(height * 0.8) + (turn++ % 2 * 4), bottom = top + (height / 12);
            for (var y = top; y < bottom && y < height; y++)
                for (var x = width / 4; x < width * 3 / 4; x++)
                {
                    var at = ((y * width) + x) * 4;
                    pixels[at + 3] = 0xC0;
                }
            mode.SetOverlay(new GameModeWindow.OverlayImage(pixels, width, height));
            Thread.Sleep(interval);
        }
    }

    /// <summary>
    /// Katman gerçekteki gibi: tam ekran WPF penceresi (eski: saydam, katmanlı, en üstte, Opacity 0; yeni: DWM'den gizli,
    /// donanımla çizilen), yazısı saniyede N kez değişir, her seferinde RenderTargetBitmap ile oyun penceresine verilir.
    /// </summary>
    private static void WindowOverlays(GameModeWindow mode, int width, int height, double rate, bool cloaked, CancellationToken stop)
    {
        var text = new System.Windows.Controls.TextBlock
        {
            FontSize = 44, Foreground = System.Windows.Media.Brushes.White, HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
            VerticalAlignment = System.Windows.VerticalAlignment.Bottom, Margin = new System.Windows.Thickness(0, 0, 0, 120),
            Background = new System.Windows.Media.SolidColorBrush(System.Windows.Media.Color.FromArgb(0xC0, 0, 0, 0)),
            Padding = new System.Windows.Thickness(16, 6, 16, 6),
        };
        var content = new System.Windows.Controls.Grid { Background = System.Windows.Media.Brushes.Transparent };
        content.Children.Add(text);
        var window = new System.Windows.Window
        {
            WindowStyle = System.Windows.WindowStyle.None, ResizeMode = System.Windows.ResizeMode.NoResize, ShowInTaskbar = false,
            ShowActivated = false, WindowStartupLocation = System.Windows.WindowStartupLocation.Manual, Left = 0, Top = 0,
            Content = content, Background = System.Windows.Media.Brushes.Transparent,
        };
        var dpi = 96.0;
        window.SourceInitialized += (_, _) =>
        {
            var handle = new System.Windows.Interop.WindowInteropHelper(window).Handle;
            dpi = GetDpiForWindow(handle);
            if (cloaked)
            {
                var on = 1;
                DwmSetWindowAttribute(handle, 13, ref on, 4);
            }
        };
        if (!cloaked)
        {
            window.AllowsTransparency = true;
            window.Topmost = true;
            window.Opacity = 0;
        }
        window.Width = width * 96.0 / Math.Max(96, GetDpiForSystem());
        window.Height = height * 96.0 / Math.Max(96, GetDpiForSystem());
        window.Show();
        var turn = 0;
        var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(1000 / rate) };
        timer.Tick += (_, _) =>
        {
            if (stop.IsCancellationRequested)
            {
                timer.Stop();
                window.Close();
                System.Windows.Threading.Dispatcher.CurrentDispatcher.InvokeShutdown();
                return;
            }
            text.Text = $"Örnek altyazı satırı {turn++}: Lucia, arabayı kenara çek.";
            content.UpdateLayout();
            int w = (int)Math.Round(content.ActualWidth * dpi / 96), h = (int)Math.Round(content.ActualHeight * dpi / 96);
            if (w <= 0 || h <= 0) return;
            var bitmap = new System.Windows.Media.Imaging.RenderTargetBitmap(w, h, dpi, dpi, System.Windows.Media.PixelFormats.Pbgra32);
            bitmap.Render(content);
            var pixels = new byte[w * h * 4];
            bitmap.CopyPixels(pixels, w * 4, 0);
            mode.SetOverlay(new GameModeWindow.OverlayImage(pixels, w, h));
        };
        timer.Start();
        System.Windows.Threading.Dispatcher.Run();
    }

    [DllImport("dwmapi.dll")] private static extern int DwmSetWindowAttribute(nint window, int attribute, ref int value, int size);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(nint window);
    [DllImport("user32.dll")] private static extern uint GetDpiForSystem();

    /// <summary>Gelişmiş yazı okuma (PaddleOCR, DirectML ile ekran kartında) saniyede N kez, gerçekteki alan boyunda.</summary>
    private static void ReadText(double rate, List<string> lines, CancellationToken stop, int w, int h)
    {
        var model = new AdvancedOcrModel();
        var reader = model.IsInstalled ? PaddleOcrReader.Create(model.Directory) : null;
        if (reader is null)
        {
            lock (lines) lines.Add("gelişmiş okuma açılamadı (model yok)");
            return;
        }
        // Altyazı alanı boyunda (1080p'nin alt beşte biri), üstünde açık renkli çizgiler (yazıya benzer).
        var pixels = new byte[w * h * 4];
        for (var y = 0; y < h; y++)
            for (var x = 0; x < w; x++)
            {
                var on = (y / 6 % 5 == 2) && (x / 9 % 3 != 0);
                var at = ((y * w) + x) * 4;
                pixels[at] = pixels[at + 1] = pixels[at + 2] = on ? (byte)235 : (byte)30;
                pixels[at + 3] = 0xFF;
            }
        var frame = new Frame(pixels, w, h, w * 4);
        var interval = 1000.0 / rate;
        var clock = System.Diagnostics.Stopwatch.StartNew();
        double total = 0;
        var count = 0;
        while (!stop.IsCancellationRequested)
        {
            var started = clock.Elapsed.TotalMilliseconds;
            try { reader.Read(frame); }
            catch (Exception error)
            {
                lock (lines) lines.Add($"gelişmiş okuma hatası: {error.GetBaseException().Message}");
                return;
            }
            var took = clock.Elapsed.TotalMilliseconds - started;
            total += took;
            count++;
            var rest = interval - took;
            if (rest > 1) Thread.Sleep((int)rest);
        }
        lock (lines) lines.Add($"gelişmiş okuma {w}x{h} [{reader.Device}]: {count} okuma, ortalama {(count > 0 ? total / count : 0):0.0} ms");
    }

    [DllImport("user32.dll")] private static extern int GetSystemMetrics(int index);
}
