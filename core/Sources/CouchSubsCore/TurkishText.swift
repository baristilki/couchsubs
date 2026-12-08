// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Ekranda zaten Türkçe olan satır (PS5'in Türkçe arayüzü): hedef dil Türkçeyken çevirmene gönderilmez (#289). Yazı
/// tanıma Türkçe harfleri bozduğu için ("Sistem Yazillml Güncellem€") çeviriden sonraki "aslıyla aynı" denetimi bu
/// satırları kaçırıyordu: motor bozuk harfleri düzeltip farklı bir metin döndürünce satır yeniden gösteriliyordu. Ölçüt
/// temkinlidir: Türkçe harf ve bilinen bir Türkçe sözcük birlikte bulunmalı; içinde Türkçe ad geçen İngilizce satır
/// ("Atatürk said...") çevrilir. Windows'taki CouchSubs.Core/TurkishText.cs ve Android'deki TurkishText.kt ile aynı kurallar.
public enum TurkishText {
    /// Türkçe harfler (ü, ö, ç İngilizce satırda ancak yabancı adda geçer; tek başına yetmez).
    static let letters: Set<Character> = ["ğ", "Ğ", "ş", "Ş", "ı", "İ", "ü", "Ü", "ö", "Ö", "ç", "Ç"]

    /// Havuz süzgecinin sözcüklerine ek, Türkçe arayüzde sık geçen ve İngilizcede olmayan sözcükler (katlanmış hâlleriyle
    /// karşılaştırılır; "sistem" yok: katlanınca İngilizce "system" ile bir harf farklı). Ardından oyunun kendi Türkçe
    /// altyazısında sık geçen konuşma sözcükleri (GitHub #337: "Yardımcı olabilir miyim, efendim?" çevrilmeye gidiyordu).
    static let commonWords: [String] = [
        "daha", "sonra", "simdi", "degil", "haydi", "tamam", "evet", "hayir", "devam", "iptal", "giris", "guncelle",
        "guncellemesi", "yazilimi", "kurulum", "sirasinda", "sisteminizi", "sistemindeki", "kapatmayin", "baglanti",
        "baglantinizi", "uzaktan", "oynama", "dosyasi", "gostergesi", "kablosunu", "bir",
        "efendim", "yardimci", "olabilir", "miyim", "misin", "musun", "nasil", "neden", "burada", "tesekkurler", "merhaba",
        "gibi", "kadar", "belki", "hemen", "benim", "senin",
    ].map { PoolFilter.fold($0).joined() }

    /// PS5'in Türkçe ana ekranı ve oyun kartı menüsünün sözcükleri ("Öne Çıkan İpuçları", "Yakın zamanda oluşturulanlar",
    /// "Oyunlarınızdan 7 hikâye", "Resmi haberler"). Yazı tanıma Türkçe harfleri düz harfe çevirince ("Yakin zamanda olu...")
    /// satır İngilizce sanılıp paketle eşleşiyor ya da çevriliyordu (beta.89, Mac).
    static let menuWords: [String] = [
        "yakin", "zamanda", "olusturulanlar", "ipuclari", "cikan", "ogrenin", "kullanmayi", "hikaye", "haberler",
        "oyunlarinizdan", "secenekler", "resmi", "yeni",
        // PS5'in Türkçe ana ekranı ve PlayStation Store'u (#1443, Windows beta.116): "Boş alan", "EN ÇOK SATANLAR", "Konsol
        // Depolama Alanı", "Yeni aylık oyunları keşfedin", "Son Oynananlar", "Pil Seviyesi", "Düzenini özelleştirme", "Yeni
        // pencere öğesi var", "Oyun Kataloğu", "İstek Listesi", "Yakın tarihli bir arkadaş etkinliği yok". İngilizce bir
        // sözcüğe bir harf yakın olanlar yok ("katalog" ~ "catalog", "planlar" ~ "planner").
        "bos", "cok", "satanlar", "konsol", "depolama", "alani", "aylik", "oyunlari", "kesfedin", "oynananlar", "seviyesi",
        "duzenini", "ozellestirme", "pencere", "ogesi", "katalogu", "istek", "liste", "listesi", "etkinlik", "etkinligi",
        "arkadas", "tarihli", "yok", "arka", "cevrimici", "icerikleri", "baglandi", "tanisma", "toplam", "saat", "pil",
        // PS5'in Türkçe ana ekranı, oyun kartı ve Uzaktan Oynama ayarları (#1576, Windows beta.117-120): "Tek Oyunculu",
        // "Kaldığınız yerden devam edin", "Mevcut etkinlik", "Etkinlik Ayrıntılarını Görüntüle", "Oyun Oyna", "Giriş
        // yapmadınız", "Cihazı Eşleştir", "Bağlantı Geçmişi", "Bağlantı Durumunu Gizle", "Kontrolün sizde olması için O
        // düğmesine basılı tutun", "DUALSHOCK 4 kablosuz kontrol cihazı bağlı", "Bu kontrol cihazını kim kullanıyor?",
        // "Grand Theft Auto serisinin en büyük, en sürükleyici açılımı geliyor", "Oyun Kütüphanesi", "Ebeveyn kontrolleri",
        // "Uygulama içi satın almalar içerir". "kontrol" yok: katlanınca İngilizce "control" ile bir harf farklı.
        "tek", "oyunculu", "kaldiginiz", "yerden", "mevcut", "ayrintilarini", "goruntule", "oyna", "yapmadiniz", "cihazi",
        "eslestir", "gecmisi", "durumunu", "gizle", "kontrolun", "dugmesine", "basili", "tutun", "kablosuz", "bagli",
        "kullaniyor", "kullanarak", "serisinin", "buyuk", "surukleyici", "geliyor", "kutuphanesi", "ebeveyn", "boyut",
        "uygulama", "almalar", "icerir", "yalnizca",
    ].map { PoolFilter.fold($0).joined() }

    /// PS5'in oyun sırasında da köşede çıkan Türkçe bildirimlerinin sözcükleri ("…, Uzaktan Oynama'yı kullanarak bağlandı.",
    /// "Kupa kazanıldı!", "Kulaklık bağlantısı kesildi.", "Kontrol cihazı pil seviyesi düşük.", "Oturum Açtı", "dinlenme
    /// moduna girecek", "Yakın başarı", "… bölümüne eklendi."). Bu satırlar oyunun ekranında da göründüğü için konsol
    /// arayüzünün işareti sayılmaz (`consoleLines`).
    static let noticeWords: [String] = [
        "baglandi", "kazanildi", "kesildi", "eklendi", "girecek", "dusuk", "acti", "kapatti", "basari",
    ].map { PoolFilter.fold($0).joined() }

    /// İngilizcede de sözcük ya da ad olan Türkçe arayüz sözcükleri ("Son Oynananlar", "Boş alan", "Yeni pencere öğesi var"):
    /// satırda ancak başka bir Türkçe sözcükle birlikte sayılır ("Alan's son" İngilizcedir).
    static let weakWords: Set<String> = Set(["son", "alan", "var"].map { PoolFilter.fold($0).joined() })

    private static let known = PoolFilter.turkishWords + commonWords + menuWords

    /// Türkçe çoğul ve iyelik ekleri (sözcük sonu, harfler düzleşmiş): "Kupalar", "Oyunları" ("oyunlarl": ı → l okunmuş),
    /// "Haberleri", "sisteminiz", "yükleniyor". -lar/-ler yalnız Türkçede sık ünsüz ya da "a"dan sonra sayılır: İngilizce
    /// "Popular", "Similar", "Dollar", "Solar", "Controller", "Butler", "Templar" Türkçe sayılmaz.
    private static let suffix = try! NSRegularExpression(
        pattern: "(?:[arnmsktyzdc]lar|[rnmsk]ler|l[ae]r[il]|l[ae]r[il]n|iyor|iniz|inizi|imiz)$")

    private static func hasSuffix(_ word: String) -> Bool {
        word.count >= 6 && suffix.firstMatch(in: word, range: NSRange(word.startIndex..., in: word)) != nil
    }

    /// Satır yüksek güvenle Türkçe mi: en az bir Türkçe harf ve en az bir bilinen Türkçe sözcük.
    public static func isSure(_ text: String) -> Bool {
        guard text.contains(where: letters.contains) else { return false }
        return PoolFilter.fold(text).contains { word in known.contains { PoolFilter.isClose(word, $0) } }
    }

    /// Türkçe harfleri yazı tanımada düz harfe dönmüş Türkçe satır mı ("Yakin zamanda olu...", "Bos alan", "EN COK
    /// SATANLAR", "Konsol Depolama Alani", "Yeni ayllk oyunlarl kesfedin"): bilinen Türkçe sözcükler ya da Türkçe ekli
    /// sözcükler (`suffix`) iki ve daha çok harfli sözcüklerin en az yarısı, en az ikisi ve en az biri İngilizcede olmayan
    /// sözcük. Tek sözcüklü satır ("Kupalar", "Haberler") en az beş harfli ve İngilizcede olmayan bilinen ya da ekli sözcükse
    /// Türkçedir. İçinde tek Türkçe sözcük geçen İngilizce satır çevrilir.
    public static func isFolded(_ text: String) -> Bool {
        let folded = PoolFilter.fold(text)
        let plain = plainWords(text)
        var strong = 0, weak = 0, words = 0
        var only = ""
        for (index, word) in folded.enumerated() where word.count >= 2 && word.contains(where: \.isLetter) {
            words += 1
            only = word
            if weakWords.contains(word) {
                weak += 1
            } else if known.contains(where: { PoolFilter.isClose(word, $0) })
                || (index < plain.count && hasSuffix(plain[index])) {
                strong += 1
            }
        }
        if words == 1 { return strong == 1 && only.count >= 5 }
        let hits = strong + weak
        return strong >= 1 && hits >= 2 && hits * 2 >= words
    }

    /// `PoolFilter.fold` ile aynı sözcükler, harf eşlemesi olmadan (küçük harf, işaretsiz, ı → i): ek denetimi gerçek "l"
    /// harfine bakar ("Premier", "Carrier" katlanınca "-ier" olur, Türkçe sayılmamalı).
    private static func plainWords(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "ı", with: "i").folding(options: [.diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Tek sözcük bilinen bir Türkçe sözcük mü (harfleri düzleşmiş de olsa: "Bos", "cok", "yok").
    public static func isTurkishWord(_ text: String) -> Bool {
        let words = PoolFilter.fold(text)
        guard words.count == 1, let word = words.first else { return false }
        return weakWords.contains(word) || known.contains { PoolFilter.isClose(word, $0) }
    }

    /// Çeviri aslıyla aynı mı (ad, sayı, zaten Türkçe yazı): iki yan Türkçe harfleri düzleştirilip (ç → c, ğ → g, ı/İ → i,
    /// ö → o, ş → s, ü → u), büyük/küçük harf ve yazı tanımanın l/ı karışıklığı gözetilmeden karşılaştırılır. Yazı tanımanın
    /// düzleştirdiği "Bos alan"ı motor "Boş alan" diye döndürünce aynı yazı yanına yeniden çiziliyordu (#1443).
    public static func isUnchanged(_ source: String, _ translation: String) -> Bool {
        TextMatch.isSimilar(PoolFilter.fold(source).joined(separator: " "), PoolFilter.fold(translation).joined(separator: " "),
                            threshold: 0.90)
    }

    /// Satır Türkçe mi (`isSure` ya da `isFolded`).
    public static func looksTurkish(_ text: String) -> Bool { isSure(text) || isFolded(text) }

    /// Satır PS5'in oyun sırasında da çıkan bildirimi mi (`noticeWords`): "Uzaktan Oynama'yı kullanarak bağlandı.", "Kupa
    /// kazanıldı!".
    public static func isConsoleNotice(_ text: String) -> Bool {
        PoolFilter.fold(text).contains { word in noticeWords.contains { PoolFilter.isClose(word, $0) } }
    }

    /// Ekranda en az bu kadar konsol arayüzü satırı (`consoleLines`) varsa ekran konsolun Türkçe arayüzüdür.
    public static let consoleScreenLines = 2

    /// Okumanın konsolun Türkçe arayüzünden satırları: Türkçe (`looksTurkish`) ve oyun sırasında da çıkan bildirim olmayan
    /// paragraflar (#1576). PS5'in Türkçe ana ekranında ("Oyunlar", "Medya içerikleri", "Tek Oyunculu", "Kaldığınız yerden
    /// devam edin") oyun kartlarının İngilizce logoları ("BLACK", "WUKONG", "share factory", "PLAYROOM") Türkçe satırların
    /// arasında okunup çevriliyor, ikiz kutuları ana ekranın öğelerini örtüyordu.
    public static func consoleLines(_ paragraphs: [String]) -> Int {
        paragraphs.filter { looksTurkish($0) && !isConsoleNotice($0) }.count
    }
}
