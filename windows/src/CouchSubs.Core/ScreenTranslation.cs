// SPDX-License-Identifier: AGPL-3.0-only

namespace CouchSubs.Core;

/// <summary>
/// "Ekranı çevir": karenin tamamı bir kez okunur, yazılar yerlerine göre gruplara ayrılır (menü, görev paneli, bilgi
/// kutusu, altyazı...) ve her grup ayrı çevrilir. TV her çeviriyi kendi İngilizce yazısının üstüne, o yazının
/// boyutunda koyar. Sürekli çalışmaz; kullanıcı tuşa basınca bir kez yapılır (Mac: CouchSubsCore/ScreenTranslation.swift).
/// </summary>
public static class ScreenTranslation
{
    /// <summary>Ekrandaki bir yazı grubu.</summary>
    /// <param name="Paragraphs">Grubun ayrı ayrı çevrilecek parçaları (başlık, cümle, menü satırı...).</param>
    /// <param name="Box">Grubun karedeki yeri, kenarlara oranla.</param>
    /// <param name="LineHeight">Satırlarının tipik yüksekliği, karenin yüksekliğine oranla; TV yazı boyunu buna göre seçer.</param>
    /// <param name="Icons">Her parçadaki kumanda simgeleri, parçadaki <see cref="ButtonIcons.Marker"/> sırasıyla.</param>
    public sealed record Group(IReadOnlyList<string> Paragraphs, TextBox Box, double LineHeight,
                               IReadOnlyList<IReadOnlyList<IconSlot>>? Icons = null)
    {
        /// <summary>GTA 6 telefonunun ekranındaki grubun rolü ve düz ekrandaki yeri (<see cref="PhoneChat"/>); telefon dışındaysa null.</summary>
        internal ScreenPhoneCard.Placement? Phone { get; init; }
    }

    /// <param name="Translation">Parçaların çevirisi, her parça ayrı satırda.</param>
    /// <param name="Icons">Çevirinin içindeki kumanda simgeleri (kareden kesilmiş); TV <c>Translation</c>'ın o yerine koyar.</param>
    public sealed record Item(string Source, string Translation, TextBox Box, double LineHeight,
                              IReadOnlyList<IconPlacement>? Icons = null)
    {
        public PhoneTextStyle? Style { get; init; }
        /// <summary>Özgün yazının görünüşü (otomatik ekran yazısı ve "Ekranı çevir"); TV ve masaüstü çeviriyi bu stilde çizer.</summary>
        public TextLook? Look { get; init; }
        /// <summary>Çevirisi aslıyla aynı (ad, "ok"): yalnız telefon kartında gösterilir, başka yerde atılır (<see cref="ScreenPhoneCard"/>).</summary>
        internal bool Unchanged { get; init; }
        /// <summary>Telefondaki yazının rolü ve düz ekrandaki yeri; kart bunlarla dizilir (<see cref="ScreenPhoneCard.Layout"/>).</summary>
        internal ScreenPhoneCard.Placement? Phone { get; init; }
        /// <summary>Birden çok parça var: TV satır satır, sola yaslı gösterir.</summary>
        public bool Paragraphs => Translation.Contains('\n');
    }

    /// <summary>
    /// Fork: GTA 6 etkileşim menüsünün satırları ("HAIR", "GREET", "STYLIST"): alt alta en az iki kısa büyük harfli
    /// etiketten oluşan grup. Ek alanda tek başına etiketler çevrilmez, menü satırları çevrilir (#460).
    /// Satırlar süzülmüş ve yukarıdan aşağıya sıralıdır; kutusuz satırlar sayılmaz.
    /// </summary>
    public static IReadOnlySet<string> MenuLines(IReadOnlyList<TextLine> lines) =>
        LineGroups([.. lines.Where(line => line.Box is not null)])
            .Where(group => group.Count > 1 && group.All(line => IsMenuLabel(line.Text)))
            .SelectMany(group => group.Select(line => MenuKey(line.Text))).ToHashSet();

    /// <summary><see cref="MenuLines"/> karşılaştırması: simge işaretleri ve boşluklar sayılmaz.</summary>
    public static string MenuKey(string text) =>
        string.Join(' ', text.Replace(ButtonIcons.Marker.ToString(), " ").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));

    /// <summary>Satırların yerine göre ilk gruplaması; menü satırları henüz bölünmemiştir.</summary>
    private static List<List<TextLine>> LineGroups(IReadOnlyList<TextLine> lines)
    {
        var groups = new List<List<TextLine>>();
        foreach (var line in lines)
        {
            var index = groups.FindLastIndex(group => Belongs(line.Box!.Value, group[^1].Box!.Value));
            // İki bağımsız sütuna değen geniş başlık/alt satır, sütunlardan birinin parçası değildir.
            if (index >= 0 && (BridgesColumns(groups[index][^1].Box!.Value, line.Box!.Value, lines)
                || BridgesColumns(line.Box!.Value, groups[index][^1].Box!.Value, lines))) index = -1;
            // Küçük harfle başlayan satır, üstündeki bitmemiş cümlenin devamıdır: satır aralığı biraz geniş ya da yanında
            // başka bir yazı olsa da o gruba katılır. Ayrı grup olunca yarım cümle tek başına çevriliyor (yapay zekâ
            // boş/aynı döndürüyor) ya da grup sınırına takılıp hiç çevrilmiyordu; bilgi kutusunun son satırı İngilizce kalıyordu.
            if (index < 0) index = groups.FindLastIndex(group => Continues(line, group[^1]));
            if (index >= 0) groups[index].Add(line);
            else groups.Add([line]);
        }
        return groups;
    }

    /// <summary>
    /// Kalabalık ekranda TV'yi kutuyla doldurmamak ve çeviriyi uzatmamak için en çok bu kadar grup çevrilir; fazlası
    /// olunca en az yazısı olanlar (tek sözcüklük etiketler) bırakılır.
    /// </summary>
    public const int MaxGroups = 30;

    /// <summary>
    /// Kareyi okuyup gruplarını sırayla çevirir. Her grup çevrilince o ana kadarki bütün sonuçlarla
    /// <paramref name="progress"/> çağrılır; böylece TV çeviriler hazırlandıkça dolar. Çevirisi aslıyla aynı olan
    /// (ad, sayı, zaten Türkçe yazı) grup gösterilmez. Çevirmen kullanılamıyorsa <see cref="TranslatorException"/> fırlatır.
    /// </summary>
    public static Task<IReadOnlyList<Item>> TranslateAsync(
        Frame frame, ITextReader reader, ITextTranslator translator,
        Action<IReadOnlyList<Item>>? progress = null, CancellationToken cancellationToken = default) =>
        TranslateAsync(frame, reader, translator, null, progress, cancellationToken);

    /// <summary>
    /// Kareyi okuyup çevirir; <paramref name="echo"/> verilirse altyazı hattının okuduğu satırlar (metinle; son altyazı
    /// yakınsa altyazı alanındakiler de) çevrilmez: altyazı zaten kendi yerinde çevriliyor (bkz. <see cref="SubtitleEcho"/>).
    /// </summary>
    public static async Task<IReadOnlyList<Item>> TranslateAsync(
        Frame frame, ITextReader reader, ITextTranslator translator, SubtitleEcho? echo,
        Action<IReadOnlyList<Item>>? progress = null, CancellationToken cancellationToken = default)
    {
        var reading = await ReadAsync(frame, reader, echo, cancellationToken).ConfigureAwait(false);
        return await TranslateAsync(reading, translator, progress, cancellationToken, frame).ConfigureAwait(false);
    }

    /// <summary>
    /// Karenin bütün yazılarını okur; <paramref name="echo"/> verilirse altyazı hattının okuduğu satırlar atılır. Çeviriler
    /// ekrandayken tuşa yeniden basınca önce bu okunur ve izi (<see cref="Fingerprint"/>) öncekiyle karşılaştırılır.
    /// </summary>
    public static async Task<Reading> ReadAsync(Frame frame, ITextReader reader, SubtitleEcho? echo, CancellationToken cancellationToken = default)
    {
        // Küçük karede (720p) köşe yazıları birkaç piksel boyundadır; büyütmek yazı tanımanın onları da bulmasını sağlar.
        // ReadScreen: altyazıya göre seçilmiş hazırlık değil, karenin bütün yazıları (bkz. ITextReader.ReadScreen).
        var reading = await Task.Run(() => reader.ReadScreen(frame.Height < 900 ? frame.Scaled(2) : frame), cancellationToken)
            .ConfigureAwait(false);
        return echo is null ? reading : echo.Filter(reading, geometry: echo.HasRecent);
    }

    /// <summary>
    /// Okunmuş karenin gruplarını çevirir. Çevirmen parçaları tek istekte çevirebiliyorsa (yapay zekâ) ekranın bütün
    /// parçaları birlikte gider ve sonuç bir kerede gelir; yoksa gruplar sırayla çevrilip hazırlandıkça bildirilir.
    /// <paramref name="frame"/> okunan kareyse yazıların içindeki kumanda simgeleri ondan kesilip çeviriye konur, her
    /// çeviri özgün yazının stilinde (zemin ve yazı rengi, kalınlık, hiza, BÜYÜK HARF; otomatik ekran yazısıyla aynı,
    /// <see cref="TextStyleSampler"/>) kendi kutusunun yerine çizilir; karede GTA 6 telefonu varsa telefonun yazıları
    /// yanında bir mesaj kartında dizilir (<see cref="ScreenPhoneCard"/>).
    /// </summary>
    public static async Task<IReadOnlyList<Item>> TranslateAsync(
        Reading reading, ITextTranslator translator,
        Action<IReadOnlyList<Item>>? progress = null, CancellationToken cancellationToken = default, Frame? frame = null)
    {
        var items = new List<Item>();
        var phone = frame is null ? null : ScreenPhoneCard.Phone(frame);
        var groups = ReadGroups(reading, false, frame, wholeScreen: true, handset: phone);
        var keep = phone is not null;
        if (frame is not null)
            groups = [.. groups.Select(group => group.Icons is null ? group
                : group with { Icons = [.. group.Icons.Select(icons => ButtonIcons.WithImages(icons, frame))] })];
        // Simgeler çeviride uydurma adlarla korunur (IconText).
        var protectedGroups = groups.Select(group => group.Paragraphs.Select(IconText.Protect).ToList()).ToList();
        if (translator.TranslatesTogether)
        {
            // Sözlükteki kısa arayüz etiketleri ("SCROLL", "SEND", "BACK") ve telefondaki kişi adları çevirmene gitmez;
            // fiyatlar adla korunur.
            var sources = groups.SelectMany(group => group.Paragraphs).ToList();
            if (sources.Count == 0) return items;
            var knowns = groups.SelectMany(group => group.Paragraphs.Select(paragraph => Known(paragraph, group))).ToList();
            var prices = protectedGroups.SelectMany(group => group.Select(p => PriceText.Protect(p.Text))).ToList();
            var asked = Enumerable.Range(0, sources.Count).Where(i => knowns[i] is null).ToList();
            var answers = asked.Count == 0 ? []
                : await translator.TranslateAllAsync([.. asked.Select(i => prices[i].Text)], cancellationToken).ConfigureAwait(false);
            cancellationToken.ThrowIfCancellationRequested();
            var translations = knowns.Select(known => known ?? "").ToList();
            for (var k = 0; k < asked.Count && k < answers.Count; k++)
                translations[asked[k]] = PriceText.Restore(answers[k], prices[asked[k]].Values);
            var next = 0;
            for (var g = 0; g < groups.Count; g++)
            {
                var group = groups[g];
                var translated = Enumerable.Range(next, group.Paragraphs.Count)
                    .Select(i => i < translations.Count ? translations[i] : "").ToList();
                next += group.Paragraphs.Count;
                if (Build(group, protectedGroups[g], translated, keep) is { } item) items.Add(Styled(item, frame));
            }
            var all = Present(items, phone);
            if (all.Count > 0) progress?.Invoke(all);
            return all;
        }
        for (var g = 0; g < groups.Count; g++)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var group = groups[g];
            var translated = new List<string>(group.Paragraphs.Count);
            for (var p = 0; p < group.Paragraphs.Count; p++)
            {
                if (Known(group.Paragraphs[p], group) is { } known)
                {
                    translated.Add(known);
                    continue;
                }
                var prices = PriceText.Protect(protectedGroups[g][p].Text);
                translated.Add(PriceText.Restore(
                    await translator.TranslateAsync(prices.Text, cancellationToken).ConfigureAwait(false), prices.Values));
            }
            if (Build(group, protectedGroups[g], translated, keep) is not { } item) continue;
            items.Add(Styled(item, frame));
            var shown = Present(items, phone);
            if (shown.Count > 0) progress?.Invoke(shown);
        }
        return Present(items, phone);
    }

    /// <summary>
    /// Oyun arayüzü sözlüğündeki kısa etiketin Türkçesi ("SCROLL" → "KAYDIR", "TIP" → "BAHŞİŞ VER"); simgeli ya da
    /// sözlükte olmayan parçada null (çevirmene gider).
    /// </summary>
    internal static string? Known(string paragraph, Group? group = null) =>
        // Telefondaki kişi adı (sohbet başlığı, listedeki ad) çevrilmez: "Rose" "Gül", "May" "Mayıs" olmasın.
        group?.Phone?.Role.KeepsText() == true ? paragraph
        : paragraph.Contains(ButtonIcons.Marker) ? null : UiCommands.TranslateLabel(paragraph);

    /// <summary>
    /// Öğeye özgün yazının görünüşü: zemin ve yazı rengi, kalınlık, dar yazı, hiza; özgün yazı BÜYÜK HARFse çeviri de
    /// büyütülür. Önceden "Ekranı çevir" her yazıyı aynı siyah kutuda gösteriyordu, otomatik ekran yazısı ise özgün
    /// stilde; kullanıcılar çevirinin "ayrı bir kutuda" durduğunu söylüyordu.
    /// </summary>
    internal static Item Styled(Item item, Frame? frame)
    {
        if (frame is null) return item;
        var (surface, look) = TextStyleSampler.Sample(frame, item.Box, [], item.Source);
        return item with
        {
            Style = surface, Look = look,
            Translation = look.Upper ? TextStyleSampler.TurkishUpper(item.Translation) : item.Translation,
        };
    }

    /// <summary>Gösterilecek öğeler: telefon varsa kartı dizilir; çevirisi aslıyla aynı öğeler (kart dışında) atılır.</summary>
    internal static IReadOnlyList<Item> Present(IReadOnlyList<Item> items, ScreenPhoneCard.Handset? phone) =>
        [.. (phone is not null ? ScreenPhoneCard.Layout(items, phone) : items).Where(item => !item.Unchanged)];

    /// <summary>Aynı ekranın iki okuması en az bu kadar benzer; yeni bir mesajın eklenmesi bile ekranı "değişmiş" yapar.</summary>
    public const double SameScreenSimilarity = 0.95;

    /// <summary>Ekranın yazılarının izi: tuşa yeniden basınca ekranın değişip değişmediği buna bakılarak anlaşılır.</summary>
    public static string Fingerprint(Reading reading) =>
        TextMatch.Normalize(string.Join(' ', Groups(reading).SelectMany(group => group.Paragraphs).Select(IconText.Plain)));

    /// <summary>
    /// İki iz aynı ekranın mı. Çeviriler ekrandayken tuşa yeniden basmak önceden hep onları kaldırıyordu: telefonda başka
    /// bir sohbete geçip basınca yeni sohbet çevrilmiyor, ekran boşalıyordu. Artık ekran değiştiyse yeni kare çevrilir,
    /// değişmediyse çeviriler kalkar (Mac ve Android ile aynı).
    /// </summary>
    public static bool IsSameScreen(string a, string b) =>
        a.Length == 0 || b.Length == 0 ? a == b : TextMatch.IsSimilar(a, b, SameScreenSimilarity);

    /// <summary>Grubun gösterilecek çevirisi; çevirisi aslıyla aynıysa (ad, sayı, zaten Türkçe yazı) null.</summary>
    private static Item? Build(Group group, IReadOnlyList<(string Text, IReadOnlyList<string> Names)> prepared,
                               IReadOnlyList<string> translations, bool keepUnchanged = false)
    {
        var changed = false;
        var texts = new List<string>(group.Paragraphs.Count);
        var slots = new List<IconSlot>();
        for (var i = 0; i < group.Paragraphs.Count; i++)
        {
            var paragraph = group.Paragraphs[i];
            var text = translations[i].Trim();
            text = text.Length == 0 ? IconText.Indexed(paragraph, slots.Count) : IconText.Restore(text, prepared[i].Names, slots.Count);
            changed |= !TextMatch.IsSimilar(TextMatch.Normalize(IconText.Plain(paragraph)), TextMatch.Normalize(IconText.Plain(text)), 0.90);
            texts.Add(text);
            slots.AddRange(group.Icons is { } all && i < all.Count ? all[i] : []);
        }
        if (!changed && !keepUnchanged) return null;
        var (translation, placements) = IconText.Render(string.Join('\n', texts), slots);
        return new Item(string.Join('\n', group.Paragraphs.Select(IconText.Plain)), translation, group.Box, group.LineHeight,
                        placements.Count > 0 ? placements : null) { Unchanged = !changed, Phone = group.Phone };
    }

    /// <summary>
    /// Satırları gruplara toplar. Kumanda ipuçları ve yazı tanıma çöpleri atılır; harfi olmayan ya da tek harfli
    /// satırlar ("23m", "9", "+") göstergedir, çevrilmez. Bir satır, üstündeki satırın hemen altındaysa, yatayda onunla
    /// üst üste biniyorsa ve yazı boyu benziyorsa o gruba katılır; küçük harfle başlayan satır üstteki bitmemiş cümleye
    /// katılır (<see cref="Continues"/>). Gruplar yukarıdan aşağı; en çok <see cref="MaxGroups"/>, en çok yazısı olanlar.
    /// <paramref name="menuRows"/> açıksa yalnız kısa büyük harfli etiketlerden oluşan grup (oyun menüsü) satır satır
    /// ayrı gruplara bölünür (<see cref="IsMenuLabel"/>).
    /// </summary>
    public static IReadOnlyList<Group> Groups(Reading reading, bool menuRows = false) =>
        ReadGroups(reading, menuRows, null);

    internal static IReadOnlyList<Group> Groups(Reading reading, bool menuRows, bool keepIdentifiers) =>
        ReadGroups(reading, menuRows, null, keepIdentifiers);

    /// <summary>
    /// <paramref name="wholeScreen"/> ("Ekranı çevir"): yazı tanımanın bozduğu fiyatlar düzelir (<see cref="PriceText.Repair"/>)
    /// ve tuş çubukları atılmaz, etiketlerine bölünür (<see cref="PromptPieces"/>): tuş simgeleri ve fiyatlar çeviriye
    /// girmez, ekranda görünür kalır; aynı satırdaki her seçenek kendi kutusunda çevrilir, çeviriler üst üste binmez.
    /// <paramref name="handset"/>: karede GTA 6 telefonu varsa ekranındaki satırlar ayrı gruplanır (<see cref="PhoneChat"/>:
    /// balon, başlık, liste).
    /// </summary>
    private static IReadOnlyList<Group> ReadGroups(Reading reading, bool menuRows, Frame? frame, bool keepIdentifiers = false,
                                                   bool wholeScreen = false, ScreenPhoneCard.Handset? handset = null)
    {
        var marked = (wholeScreen ? new Reading(reading.Lines.Select(Repaired)) : reading).WithButtonIcons();
        if (wholeScreen)
            marked = new Reading(marked.Lines.SelectMany(line =>
                line.Icons is not { Count: > 0 } && line.Box is not null && (ButtonPrompts.IsPrompt(line.Text) || HasWideGap(line))
                    ? PromptPieces(line) : [line]));
        // Tam ekranda yalnız aksi halde atılacak kumanda ipuçlarında kareye bak.
        if (frame is not null)
            marked = new Reading(marked.Lines.Select(line => line.Icons is not { Count: > 0 } && ButtonPrompts.IsPrompt(line.Text)
                ? ButtonIcons.MarkFree(line, frame) : line));
        var lines = marked.WithoutButtonPrompts().WithoutOcrNoise(keepIdentifiers).Lines
            .Where(line => line.Box is not null && IsWords(line.Text))
            .OrderBy(line => line.Box!.Value.Top).ThenBy(line => line.Box!.Value.Left)
            .ToList();
        if (handset is null) return GroupsFromLines(lines, menuRows);
        var onPhone = lines.Where(line => PhoneChat.OnScreen(handset.Flat(line.Box!.Value))).ToList();
        if (onPhone.Count == 0) return GroupsFromLines(lines, menuRows);
        return [.. GroupsFromLines([.. lines.Where(line => !PhoneChat.OnScreen(handset.Flat(line.Box!.Value)))], menuRows),
                .. PhoneChat.Groups(onPhone, handset)];
    }

    /// <summary>"Ekranı çevir"in grupları; karede telefon varsa ekranının satırları ayrı gruplanır (sınamalar için).</summary>
    internal static IReadOnlyList<Group> ScreenGroups(Reading reading, ScreenPhoneCard.Handset? handset) =>
        ReadGroups(reading, false, null, wholeScreen: true, handset: handset);

    /// <summary>Satırın ve sözcüklerinin fiyat düzeltmesi (uzunluk değişmez).</summary>
    internal static TextLine Repaired(TextLine line) => line with
    {
        Text = PriceText.Repair(line.Text),
        Words = line.Words is { } words ? [.. words.Select(word => word with { Text = PriceText.Repair(word.Text) })] : null,
    };

    /// <summary>
    /// Tuş çubuğunun etiketleri: tuş adları ve simgeleri ("R1", "△", okunmuş "X"/"O"), fiyatlar ("$10") ve harfsiz
    /// parçalar ayırıcıdır, çeviriye girmez; aralarındaki her sözcük öbeği ayrı satır olur, kutusu sözcüklerinin yeri.
    /// Sözcük yerleri biliniyorsa geniş boşluk da ayırır ("TIP $10   ORDER   BARTENDER"). İki harfi olmayan öbek atılır.
    /// </summary>
    internal static IReadOnlyList<TextLine> PromptPieces(TextLine line)
    {
        if (line.Box is not { } box) return [line];
        var measured = line.Words is { Count: > 0 };
        var words = measured ? line.Words! : ButtonIcons.Estimate(line.Text, box);
        var gap = measured ? WideGap(words) : double.PositiveInfinity;
        var runs = new List<List<TextWord>> { new() };
        foreach (var word in words)
        {
            if (IsPromptSeparator(word.Text))
            {
                runs.Add([]);
                continue;
            }
            if (runs[^1].Count > 0 && word.Box.Left - runs[^1][^1].Box.Right > gap) runs.Add([]);
            runs[^1].Add(word);
        }
        return [.. runs.Where(run => run.Sum(word => word.Text.Count(char.IsLetter)) >= 2).Select(run =>
        {
            var span = run.Select(word => word.Box).Aggregate((a, b) => a.Union(b));
            return new TextLine(string.Join(' ', run.Select(word => word.Text)), new TextBox(span.Left, box.Top, span.Right, box.Bottom),
                                line.Confidence, run);
        })];
    }

    /// <summary>Sözcüklerin arasında bu kadar boşluk (harf başına ortalama genişliğin üç katı) ayrı seçenek demektir.</summary>
    private static double WideGap(IReadOnlyList<TextWord> words)
    {
        var chars = words.Sum(word => word.Text.Length);
        return chars == 0 ? double.PositiveInfinity : words.Sum(word => word.Box.Right - word.Box.Left) / chars * 3;
    }

    /// <summary>Sözcük yerleri bilinen satırda aynı satıra düşmüş ayrı seçenekler var mı (geniş boşluk).</summary>
    internal static bool HasWideGap(TextLine line)
    {
        if (line.Words is not { Count: >= 2 } words) return false;
        var gap = WideGap(words);
        return words.Zip(words.Skip(1)).Any(pair => pair.Second.Box.Left - pair.First.Box.Right > gap);
    }

    /// <summary>Tuş çubuğunda çeviriye girmeyen parça: tuş adı/simgesi, tek harf (okunmuş simge), fiyat ya da harfsiz parça.</summary>
    internal static bool IsPromptSeparator(string word)
    {
        var core = word.Trim('(', ')', '[', ']', '{', '}', '<', '>');
        return ButtonIcons.IsButtonName(core) || PriceText.IsMoney(core) || !core.Any(char.IsLetter) || (core.Length == 1 && core != "a");
    }

    // Satırlar süzülmüş, kutulu ve yukarıdan aşağıya sıralıdır.
    internal static IReadOnlyList<Group> GroupsFromLines(IReadOnlyList<TextLine> lines, bool menuRows)
    {
        var groups = LineGroups(lines);
        // GTA 6'nın etkileşim menüsü ("HAIR △" / "GREET ✕" / "STYLIST L2"): her satırın sağında kendi tuş simgesi var.
        // Satırlar tek kutuda çevrilince kutu satır aralığını tutmuyor, çeviriler simgelerinin yanından kayıyordu ("SAÇ"
        // HAIR ile GREET arasına düşüyor, HAIR açıkta kalıyordu). Her satır ayrı grup olunca çevirisi kendi satırının
        // üstüne, simgesinin yanına konur.
        if (menuRows)
            groups = [.. groups.SelectMany(group => group.Count > 1 && group.All(line => IsMenuLabel(line.Text))
                ? group.Select(line => new List<TextLine> { line })
                : [group])];
        return [.. Busiest(groups).Select(group =>
        {
            var heights = group.Select(line => line.Box!.Value.Bottom - line.Box!.Value.Top).OrderBy(value => value).ToList();
            var box = group.Select(line => line.Box!.Value).Aggregate((a, b) => a.Union(b));
            var icons = ParagraphIcons(group);
            return new Group(Paragraphs(group), box, heights[heights.Count / 2], icons.Any(list => list.Count > 0) ? icons : null);
        })];
    }

    /// <summary>
    /// Kalabalık ekranda en çok yazısı olan <see cref="MaxGroups"/> grup, yukarıdan aşağı sırasıyla. Önceden en üstteki
    /// gruplar alınıyordu: menü ve gösterge etiketleri sınırı doldurunca ekranın alt yarısındaki bilgi kutusu ve
    /// açıklamalar hiç çevrilmiyordu ("Ekranı çevir yazıların yarısını çeviriyor").
    /// </summary>
    private static IEnumerable<List<TextLine>> Busiest(List<List<TextLine>> groups) =>
        groups.Count <= MaxGroups ? groups
            : groups.Select((group, index) => (Group: group, Index: index, Letters: group.Sum(line => line.Text.Count(char.IsLetter))))
                .OrderByDescending(entry => entry.Letters).ThenBy(entry => entry.Index)
                .Take(MaxGroups).OrderBy(entry => entry.Index).Select(entry => entry.Group);

    /// <summary>
    /// Alt satır, üstteki satırın bitmemiş cümlesini sürdürüyor: küçük harfle başlıyor, üstteki cümle sonu işaretiyle
    /// bitmiyor, yazı boyu benzer, yatayda üst üste ve arada satır yüksekliğinin bir buçuk katından az boşluk var.
    /// </summary>
    private static bool Continues(TextLine lower, TextLine upper)
    {
        var first = lower.Text.FirstOrDefault(char.IsLetter);
        if (!char.IsLower(first) || SubtitleStabilizer.EndsSentence(upper.Text.Trim())) return false;
        TextBox below = lower.Box!.Value, above = upper.Box!.Value;
        double a = above.Bottom - above.Top, b = below.Bottom - below.Top;
        if (Math.Max(a, b) > Math.Min(a, b) * 1.6) return false;
        if (below.Top - above.Bottom >= Math.Max(a, b) * 1.5 || below.Top < above.Top) return false;
        var overlap = Math.Min(below.Right, above.Right) - Math.Max(below.Left, above.Left);
        var narrower = Math.Min(below.Right - below.Left, above.Right - above.Left);
        return overlap > 0 && overlap >= narrower * 0.5;
    }

    // Geniş kutu, yan yana duran iki ayrı satırı birbirine bağlamasın. Yalnız filtrelenmiş OCR satırları kullanılır.
    private static bool BridgesColumns(TextBox wide, TextBox column, IReadOnlyList<TextLine> lines) =>
        lines.Any(line =>
        {
            var peer = line.Box!.Value;
            if (Math.Min(column.Right, peer.Right) > Math.Max(column.Left, peer.Left)) return false;
            var rowOverlap = Math.Min(column.Bottom, peer.Bottom) - Math.Max(column.Top, peer.Top);
            if (rowOverlap <= 0 || rowOverlap < Math.Min(column.Bottom - column.Top, peer.Bottom - peer.Top) * 0.5) return false;
            return (Belongs(column, wide) && Belongs(peer, wide))
                || (Belongs(wide, column) && Belongs(wide, peer));
        });

    /// <summary>Alt satır üsttekinin hemen altında (arada satır yüksekliğinin %80'inden az), yatayda onunla üst üste ve yazı boyu benzer.</summary>
    private static bool Belongs(TextBox lower, TextBox upper)
    {
        double a = upper.Bottom - upper.Top, b = lower.Bottom - lower.Top;
        if (Math.Max(a, b) > Math.Min(a, b) * 1.6) return false;
        if (lower.Top - upper.Bottom >= Math.Max(a, b) * 0.8 || lower.Top < upper.Top) return false;
        var overlap = Math.Min(lower.Right, upper.Right) - Math.Max(lower.Left, upper.Left);
        var narrower = Math.Min(lower.Right - lower.Left, upper.Right - upper.Left);
        return overlap > 0 && overlap >= narrower * 0.5;
    }

    /// <summary>
    /// Grubun satırlarını ayrı çevrilecek parçalara böler. Önceki satır cümleyi bitirdiyse ya da kısa bir başlık/menü
    /// satırıysa (en çok üç sözcük, noktalamasız) ve yeni satır büyük harfle başlıyorsa yeni parça başlar; yoksa satır
    /// öncekinin devamıdır (cümle iki satıra sarılmış).
    /// </summary>
    internal static IReadOnlyList<string> Paragraphs(IReadOnlyList<TextLine> lines)
    {
        var result = new List<string>();
        foreach (var line in lines.Select(line => line.Text.Trim()))
        {
            if (result.Count > 0 && !StartsNew(result[^1], line)) result[^1] += " " + line;
            else result.Add(line);
        }
        return result;
    }

    /// <summary><see cref="Paragraphs"/> ile aynı bölmede her parçanın kumanda simgeleri, metindeki sırasıyla.</summary>
    internal static IReadOnlyList<IReadOnlyList<IconSlot>> ParagraphIcons(IReadOnlyList<TextLine> lines)
    {
        var texts = new List<string>();
        var result = new List<List<IconSlot>>();
        foreach (var line in lines)
        {
            var text = line.Text.Trim();
            var icons = line.Icons ?? [];
            if (texts.Count > 0 && !StartsNew(texts[^1], text))
            {
                texts[^1] += " " + text;
                result[^1].AddRange(icons);
            }
            else
            {
                texts.Add(text);
                result.Add([.. icons]);
            }
        }
        return result;
    }

    private static bool StartsNew(string previous, string line) =>
        SubtitleStabilizer.EndsSentence(previous) ||
        (char.IsUpper(line[0]) && WordCount(previous) <= 3 && !previous.EndsWith(','));

    /// <summary>
    /// Oyun menüsünün bir satırı: en çok <see cref="MenuLabelWords"/> sözcük, küçük harf yok ("HAIR", "MAYBE LATER",
    /// "NECKLACE ($475)"). Bilgi kutusu ve konuşma büyük-küçük harf karışıktır; onlar bölünmez.
    /// </summary>
    internal static bool IsMenuLabel(string text) =>
        text.Any(char.IsLetter) && !text.Any(char.IsLower) && WordCount(text) <= MenuLabelWords;

    internal const int MenuLabelWords = 5;

    /// <summary>En az iki harfi ve iki harfli bir sözcüğü olan satır yazıdır; geri kalanı sayı ve simgedir.</summary>
    internal static bool IsWords(string text) =>
        text.Count(char.IsLetter) >= 2 &&
        text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Any(word => word.Count(char.IsLetter) >= 2);

    private static int WordCount(string text) => text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;

    /// <summary>
    /// Karenin iki okunuşunu birleştirir: <paramref name="raw"/> (olduğu gibi okunan kare) bütünüyle alınır,
    /// <paramref name="extra"/>'dan (ör. yalnız beyaz yazı bırakılarak okunan kare; açık sahnedeki beyaz altyazıyı ancak o
    /// bulur) yalnız ham okumadaki hiçbir satırla üst üste binmeyen satırlar eklenir. Aynı yazı iki kez çevrilmez.
    /// </summary>
    public static Reading Combined(Reading raw, Reading extra)
    {
        var boxes = raw.Lines.Where(line => line.Box is not null).Select(line => line.Box!.Value).ToList();
        var added = extra.Lines.Where(line => line.Box is { } box && !boxes.Any(other => Overlaps(box, other)));
        return new Reading(raw.Lines.Concat(added).OrderBy(line => line.Box?.Top ?? 0));
    }

    private static bool Overlaps(TextBox a, TextBox b) =>
        Math.Min(a.Right, b.Right) > Math.Max(a.Left, b.Left) && Math.Min(a.Bottom, b.Bottom) > Math.Max(a.Top, b.Top);

    /// <summary>Çevirilerin TV'de kalma süresi (ms): yazı çoksa daha uzun; tuşa yeniden basınca hemen kalkar.</summary>
    public static int DisplayMilliseconds(IReadOnlyList<Item> items) =>
        Math.Clamp(8000 + (items.Sum(item => item.Translation.Length) * 50), 12000, 60000);
}
