// SPDX-License-Identifier: AGPL-3.0-only

using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace CouchSubs.App.Views;

/// <summary>
/// Fork: oyun modu. PS5 görüntüsü <see cref="GameModeWindow"/>'da (WPF'siz, DirectX, tam ekran) en düşük gecikmeyle
/// gösterilir. Altyazı, kutular ve ek alanlar bu pencerenin ikinci bir kopyasında (katman) yerleşir, ama ekranda
/// görünmez: katman değiştikçe kendini görüntüye çizer, oyun penceresi onu karenin üstüne basar. Böylece tek pencere
/// vardır; OBS'in Oyun Yakalama'sı altyazıyı da alır. Asıl yayın penceresi oyun modu boyunca simge durumunda bekler
/// (görüntüyü ikinci kez çizip ekran kartını yormaz). Esc ya da F11 (oyun penceresinde) ve menüdeki seçenek kapatır.
/// </summary>
public sealed partial class StreamWindow
{
    /// <summary>Bu pencere oyun modunun altyazı katmanı mı (görüntü çizmez, saydam, tıklamaları geçirir).</summary>
    private readonly bool overlay;
    private GameModeWindow? gameMode;
    private StreamWindow? gameOverlay;
    /// <summary>Oyun modu katmanı: kendi görüntüsünü buraya verir (asıl pencere oyun penceresine iletir).</summary>
    private Action<GameModeWindow.OverlayImage?>? overlaySink;
    private WindowState stateBeforeGameMode;

    private bool GameModeOn => gameMode is not null;

    /// <summary>Katman penceresinin görünüşü (kurucuda, gösterilmeden önce).</summary>
    private void InitOverlay()
    {
        // Fork: katman ekranda hiç görünmez (içeriği oyun penceresine basılır). Eskiden saydam, en üstte, tam ekran bir
        // pencereydi (Opacity 0): WPF onu yazılımla çizip her değişimde 14,7 MB'ı masaüstü birleştiricisine veriyor,
        // birleştirici de her karede oyun penceresinin üstüne katıyordu. Artık donanımla çizilir ve DWM'den gizlenir
        // (cloak); yerleşim ve RenderTargetBitmap aynen çalışır.
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        ShowActivated = false;
        WindowStartupLocation = WindowStartupLocation.Manual;
        Title = "CouchSubs";
        SourceInitialized += (_, _) =>
        {
            var handle = new WindowInteropHelper(this).Handle;
            var style = GetWindowLongW(handle, GwlExStyle);
            SetWindowLongW(handle, GwlExStyle, style | WsExTransparent | WsExNoActivate | WsExToolWindow);
            var cloak = 1;
            DwmSetWindowAttribute(handle, DwmwaCloak, ref cloak, sizeof(int));
        };
    }

    /// <summary>Oyun modunu açar ya da kapatır (menü ve G tuşu).</summary>
    private void ToggleGameMode()
    {
        if (GameModeOn)
        {
            StopGameMode();
            return;
        }
        if (!controller.GameVideoActive) return;
        var handle = new WindowInteropHelper(this).Handle;
        var info = new MonitorInfo { cbSize = (uint)Marshal.SizeOf<MonitorInfo>() };
        if (!GetMonitorInfoW(MonitorFromWindow(handle, 2), ref info)) return;
        var screen = info.rcMonitor;
        gameMode = GameModeWindow.Open(controller.GameVideo, new Vortice.RawRect(screen.Left, screen.Top, screen.Right, screen.Bottom),
            () => controller.StreamSuperResolution,
            line => CouchSubs.RemotePlay.RemotePlayLog.Note($"yayın penceresi: {line}"),
            () => Dispatcher.BeginInvoke(StopGameMode),
            controller.StreamShowFps,
            on => Dispatcher.BeginInvoke(() => controller.StreamShowFps = on),
            () => controller.StreamSharpness);
        // Katman, oyun penceresiyle aynı ekranı kaplar (WPF birimine çevrilmiş).
        var dpi = VisualTreeHelper.GetDpi(this);
        var mode = gameMode;
        gameOverlay = new StreamWindow(controller, overlay: true)
        {
            Left = screen.Left / dpi.DpiScaleX,
            Top = screen.Top / dpi.DpiScaleY,
            Width = (screen.Right - screen.Left) / dpi.DpiScaleX,
            Height = (screen.Bottom - screen.Top) / dpi.DpiScaleY,
            // Katman ekranın sol üstünden başlar; kutu yerleri oyun penceresinin pikselleriyle aynıdır.
            blurSink = areas => mode.SetBlurAreas(areas),
            overlaySink = image => mode.SetOverlay(image),
        };
        gameOverlay.Show();
        // Asıl pencere simge durumuna küçülür: görev çubuğunda ikinci bir görüntü penceresi kalmaz, görüntü iki kez çizilmez.
        stateBeforeGameMode = WindowState;
        WindowState = WindowState.Minimized;
    }

    private void StopGameMode()
    {
        var wasOn = gameMode is not null;
        gameMode?.Dispose();
        gameMode = null;
        gameOverlay?.Close();
        gameOverlay = null;
        if (!wasOn) return;
        WindowState = stateBeforeGameMode == WindowState.Minimized ? WindowState.Normal : stateBeforeGameMode;
        Activate();
    }

    /// <summary>
    /// Katman penceresi: altyazı katmanını ekranın pikselleriyle görüntüye çizer ve oyun penceresine verir. Yazı ve
    /// kutular değiştikçe (yerleştikten sonra) çağrılır; boş katmanda boş görüntü gider.
    /// </summary>
    private void SendOverlayImage()
    {
        if (overlaySink is null) return;
        var content = (FrameworkElement)Content;
        var dpi = VisualTreeHelper.GetDpi(this);
        int width = (int)Math.Round(content.ActualWidth * dpi.DpiScaleX), height = (int)Math.Round(content.ActualHeight * dpi.DpiScaleY);
        if (width <= 0 || height <= 0) return;
        var visible = linesPanel.Children.Count > 0 || regionLayer.Children.Count > 0 || regionsPanel.Children.Count > 0
                      || cover.Visibility == Visibility.Visible;
        if (!visible)
        {
            overlaySink(null);
            return;
        }
        var bitmap = new RenderTargetBitmap(width, height, 96 * dpi.DpiScaleX, 96 * dpi.DpiScaleY, PixelFormats.Pbgra32);
        bitmap.Render(content);
        var pixels = new byte[width * height * 4];
        bitmap.CopyPixels(pixels, width * 4, 0);
        overlaySink(new GameModeWindow.OverlayImage(pixels, width, height));
    }

    private const int GwlExStyle = -20;
    private const int WsExTransparent = 0x20, WsExNoActivate = 0x08000000, WsExToolWindow = 0x80;
    /// <summary>DWMWA_CLOAK: pencere masaüstü birleştiricisinde gizlenir (çizilir ama ekrana katılmaz).</summary>
    private const int DwmwaCloak = 13;

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeRect
    {
        public int Left, Top, Right, Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo
    {
        public uint cbSize;
        public NativeRect rcMonitor;
        public NativeRect rcWork;
        public uint dwFlags;
    }

    [DllImport("user32.dll")] private static extern int GetWindowLongW(nint handle, int index);
    [DllImport("dwmapi.dll")] private static extern int DwmSetWindowAttribute(nint handle, int attribute, ref int value, int size);
    [DllImport("user32.dll")] private static extern int SetWindowLongW(nint handle, int index, int value);
    [DllImport("user32.dll")] private static extern nint MonitorFromWindow(nint handle, uint flags);
    [DllImport("user32.dll")] private static extern bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);
}
