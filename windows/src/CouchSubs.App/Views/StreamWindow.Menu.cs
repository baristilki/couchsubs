// SPDX-License-Identifier: AGPL-3.0-only

using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using CouchSubs.Core;
using CouchSubs.Shell;

namespace CouchSubs.App.Views;

/// <summary>
/// Yayın penceresinin sağ tık menüsü: tam ekran, oyun sesi (sessiz, düzey), oyunun altyazısının örtüsü ve çevirinin
/// yeri. Menü ayrı bir açılır pencere olduğundan Discord/OBS'in pencere yakalamasına girmez; pencerenin kendisinde
/// düğme olmaz (yayında görünürdü). Koyu, yarı saydam.
/// </summary>
public sealed partial class StreamWindow
{
    private static readonly Brush MenuBackground = Frozen(new SolidColorBrush(Color.FromArgb(0xE0, 0x16, 0x17, 0x1B)));
    private static readonly Brush MenuBorder = Frozen(new SolidColorBrush(Color.FromArgb(0x40, 0xFF, 0xFF, 0xFF)));

    private static Brush Frozen(Brush brush)
    {
        brush.Freeze();
        return brush;
    }

    /// <summary>Fork: menünün görünümü (Views/StreamMenuStyle.xaml): uygulamanın koyu yüzeyi, yarı saydam, yuvarlak köşe.</summary>
    private static readonly Lazy<ResourceDictionary> MenuLook = new(() => new ResourceDictionary
    {
        Source = new Uri("pack://application:,,,/CouchSubs;component/Views/StreamMenuStyle.xaml"),
    });

    private void InitMenu()
    {
        ContextMenu = new ContextMenu();
        try
        {
            ContextMenu.Resources.MergedDictionaries.Add(MenuLook.Value);
            ContextMenu.Style = (Style)MenuLook.Value["StreamMenu"];
        }
        catch (Exception)
        {
            // Görünüm yüklenemezse eski koyu menü.
            ContextMenu.Background = MenuBackground;
            ContextMenu.BorderBrush = MenuBorder;
            ContextMenu.Foreground = Brushes.White;
            ContextMenu.Padding = new Thickness(4);
        }
        // Her açılışta güncel durumla yeniden kurulur (sessiz, düzey, örtü seçimi).
        ContextMenuOpening += (_, _) => BuildMenu();
        BuildMenu();
    }

    private void BuildMenu()
    {
        var text = Localizer.Current;
        var menu = ContextMenu!;
        menu.Items.Clear();
        menu.Items.Add(Item(text[fullScreen ? "Exit full screen (Esc)" : "Full screen (F11)"], ToggleFullScreen));
        // Fork: oyun modu: DirectX tam ekran, en düşük gecikme (oyun penceresinde Esc ile çıkılır).
        if (controller.GameVideoActive || GameModeOn)
            menu.Items.Add(Item(text[GameModeOn ? "Exit game mode" : "Game mode: full screen, lowest latency (G)"], ToggleGameMode,
                isChecked: GameModeOn));
        // Fork: FPS göstergesi (F): kare hızı ve kare başına süre; oyun modunda adım adım.
        menu.Items.Add(Item(text["Show FPS (F)"], () => controller.StreamShowFps = !controller.StreamShowFps,
            isChecked: controller.StreamShowFps));
        menu.Items.Add(new Separator());
        menu.Items.Add(Item(text["Mute game sound (M)"], () => controller.StreamGameMuted = !controller.StreamGameMuted,
            isChecked: controller.StreamGameMuted));
        var volume = text.Format("Game sound: %lld%%", controller.StreamGameVolume);
        var level = new MenuItem { Header = volume };
        level.Items.Add(Item(text["Louder (+)"], () =>
        {
            controller.StreamGameMuted = false;
            controller.StreamGameVolume += 10;
        }, keepOpen: true));
        level.Items.Add(Item(text["Quieter (-)"], () => controller.StreamGameVolume -= 10, keepOpen: true));
        foreach (var step in new[] { 100, 75, 50, 25 })
            level.Items.Add(Item($"{step}%", () =>
            {
                controller.StreamGameMuted = false;
                controller.StreamGameVolume = step;
            }, isChecked: !controller.StreamGameMuted && controller.StreamGameVolume == step));
        menu.Items.Add(Styled(level));
        // Fork: oyun görüntüsünün keskinliği (ekran kartında).
        var sharp = Styled(new MenuItem { Header = text["Picture sharpness"] });
        foreach (var (step, label) in new[] { (0, "Off"), (1, "Slight"), (2, "Medium"), (3, "Strong") })
            sharp.Items.Add(Item(text[label], () => controller.StreamSharpness = step, isChecked: controller.StreamSharpness == step));
        menu.Items.Add(sharp);
        // Fork: oynarken düşük gecikme (kuyruksuz) ya da yayın için akıcı (eşit aralıklı) gösterim.
        menu.Items.Add(Item(text["Low latency (for playing)"], () => controller.StreamLowLatency = !controller.StreamLowLatency,
            isChecked: controller.StreamLowLatency));
        // Fork: DirectX görüntü motoru ve NVIDIA RTX büyütmesi (deneysel).
        menu.Items.Add(Item(text["DirectX picture engine (experimental)"], () => controller.StreamDirectX = !controller.StreamDirectX,
            isChecked: controller.StreamDirectX));
        if (controller.StreamDirectX)
            menu.Items.Add(Item(text["NVIDIA RTX upscaling"], () => controller.StreamSuperResolution = !controller.StreamSuperResolution,
                isChecked: controller.StreamSuperResolution));
        menu.Items.Add(new Separator());
        // Fork: oyuna uyan kendi görünümümüz (renk, boy, örtü, yer) tek tıkla; kapalıyken CouchSubs'ın kendi ayarları.
        menu.Items.Add(Item(text["Fit to the game (our own look)"], () => controller.StreamOwnLook = !controller.StreamOwnLook,
            isChecked: controller.StreamOwnLook));
        if (!controller.StreamOwnLook)
        {
            menu.Items.Add(new Separator());
            menu.Items.Add(Item(text["Close the window"], Close));
            return;
        }
        var cover = Styled(new MenuItem { Header = text["Game subtitle"] });
        foreach (var (choice, label) in new[]
                 {
                     (StreamCover.Blur, "Blur it (no background)"),
                     (StreamCover.Dark, "Cover with a dark box"),
                     (StreamCover.None, "Leave it (translation above)"),
                 })
            cover.Items.Add(Item(text[label], () => controller.StreamCover = choice, isChecked: controller.StreamCover == choice));
        menu.Items.Add(cover);
        menu.Items.Add(Item(text["Reset position"], () =>
        {
            controller.StreamFreePosition = StreamLayout.DefaultFreePosition;
            controller.StreamPlacement = StreamPlacement.OnGameSubtitle;
        }));
        menu.Items.Add(new Separator());
        menu.Items.Add(Item(text["Close the window"], Close));
    }

    /// <summary>Alt menüler de koyu ve yarı saydam açılsın.</summary>
    private static MenuItem Styled(MenuItem item) => item;

    private MenuItem Item(string header, Action action, bool? isChecked = null, bool keepOpen = false)
    {
        var item = new MenuItem
        {
            Header = header,
            IsCheckable = isChecked is not null,
            IsChecked = isChecked == true,
            StaysOpenOnClick = keepOpen,
        };
        item.Click += (_, _) =>
        {
            action();
            // Düzey değişince başlıktaki yüzde de güncellensin (menü açık kalıyorsa).
            if (keepOpen) Dispatcher.BeginInvoke(BuildMenuHeaderOnly);
        };
        return item;
    }

    /// <summary>Menü açıkken yalnız düzey satırının yazısı güncellenir (alt menü kapanmasın diye yeniden kurulmaz).</summary>
    private void BuildMenuHeaderOnly()
    {
        if (ContextMenu is null) return;
        var header = Localizer.Current.Format("Game sound: %lld%%", controller.StreamGameVolume);
        foreach (var item in ContextMenu.Items.OfType<MenuItem>())
            if (item.Items.Count > 0 && item.Header is string current && current.Contains('%')) item.Header = header;
    }
}
