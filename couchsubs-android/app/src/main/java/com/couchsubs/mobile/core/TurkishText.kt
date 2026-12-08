// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

/**
 * Ekranda zaten Türkçe olan satır (PS5'in Türkçe arayüzü): hedef dil Türkçeyken çevirmene gönderilmez (#289). Yazı
 * tanıma Türkçe harfleri bozduğu için ("Sistem Yazillml Güncellem€") çeviriden sonraki "aslıyla aynı" denetimi bu
 * satırları kaçırıyordu: motor bozuk harfleri düzeltip farklı bir metin döndürünce satır yeniden gösteriliyordu. Ölçüt
 * temkinlidir: Türkçe harf ve bilinen bir Türkçe sözcük birlikte bulunmalı; içinde Türkçe ad geçen İngilizce satır
 * ("Atatürk said...") çevrilir. Windows'taki TurkishText.cs ve Mac'teki TurkishText.swift ile aynı kurallar.
 */
object TurkishText {
    /** Türkçe harfler (ü, ö, ç İngilizce satırda ancak yabancı adda geçer; tek başına yetmez). */
    private val letters = setOf('ğ', 'Ğ', 'ş', 'Ş', 'ı', 'İ', 'ü', 'Ü', 'ö', 'Ö', 'ç', 'Ç')

    /**
     * Havuz süzgecinin sözcüklerine ek, Türkçe arayüzde sık geçen ve İngilizcede olmayan sözcükler (katlanmış hâlleriyle
     * karşılaştırılır; "sistem" yok: katlanınca İngilizce "system" ile bir harf farklı). Ardından oyunun kendi Türkçe
     * altyazısında sık geçen konuşma sözcükleri (GitHub #337: "Yardımcı olabilir miyim, efendim?" çevrilmeye gidiyordu).
     */
    internal val commonWords = listOf(
        "daha", "sonra", "simdi", "degil", "haydi", "tamam", "evet", "hayir", "devam", "iptal", "giris", "guncelle",
        "guncellemesi", "yazilimi", "kurulum", "sirasinda", "sisteminizi", "sistemindeki", "kapatmayin", "baglanti",
        "baglantinizi", "uzaktan", "oynama", "dosyasi", "gostergesi", "kablosunu", "bir", "canli", "yayin",
        "efendim", "yardimci", "olabilir", "miyim", "misin", "musun", "nasil", "neden", "burada", "tesekkurler", "merhaba",
        "gibi", "kadar", "belki", "hemen", "benim", "senin",
    ).map { PoolFilter.fold(it).joinToString("") }

    private val known by lazy { PoolFilter.turkishWords + commonWords }

    /**
     * Tek sözcük, Türkçe harfi bozulmuş olsa da bilinen bir Türkçe sözcük mü ("Canli": yayın arayüzü). Otomatik ekran
     * yazısındaki kısa etiket içindir; İngilizce sözcük olan etiketler ("ON", "MAP") bu listede yoktur.
     */
    fun isKnownWord(text: String): Boolean = PoolFilter.fold(text).singleOrNull()?.let { it in known } ?: false

    /**
     * PS5'in Türkçe ana ekranı ve oyun kartı menüsünün sözcükleri ("Öne Çıkan İpuçları", "Yakın zamanda oluşturulanlar",
     * "Oyunlarınızdan 7 hikâye", "Resmi haberler"). Yazı tanıma Türkçe harfleri düz harfe çevirince ("Yakin zamanda olu...")
     * satır İngilizce sanılıp paketle eşleşiyor ya da çevriliyordu (beta.89, Mac).
     */
    internal val menuWords = listOf(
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
    ).map { PoolFilter.fold(it).joinToString("") }

    /**
     * PS5'in oyun sırasında da köşede çıkan Türkçe bildirimlerinin sözcükleri ("…, Uzaktan Oynama'yı kullanarak bağlandı.",
     * "Kupa kazanıldı!", "Kulaklık bağlantısı kesildi.", "Kontrol cihazı pil seviyesi düşük.", "Oturum Açtı", "dinlenme
     * moduna girecek", "Yakın başarı", "… bölümüne eklendi."). Bu satırlar oyunun ekranında da göründüğü için konsol
     * arayüzünün işareti sayılmaz ([consoleLines]).
     */
    internal val noticeWords = listOf(
        "baglandi", "kazanildi", "kesildi", "eklendi", "girecek", "dusuk", "acti", "kapatti", "basari",
    ).map { PoolFilter.fold(it).joinToString("") }

    /**
     * İngilizcede de sözcük ya da ad olan Türkçe arayüz sözcükleri ("Son Oynananlar", "Boş alan", "Yeni pencere öğesi var"):
     * satırda ancak başka bir Türkçe sözcükle birlikte sayılır ("Alan's son" İngilizcedir).
     */
    internal val weakWords: Set<String> = listOf("son", "alan", "var").map { PoolFilter.fold(it).joinToString("") }.toSet()

    /**
     * Türkçe çoğul ve iyelik ekleri (sözcük sonu, harfler düzleşmiş): "Kupalar", "Oyunları" ("oyunlarl": ı → l okunmuş),
     * "Haberleri", "sisteminiz", "yükleniyor". -lar/-ler yalnız Türkçede sık ünsüz ya da "a"dan sonra sayılır: İngilizce
     * "Popular", "Similar", "Dollar", "Solar", "Controller", "Butler", "Templar" Türkçe sayılmaz.
     */
    private val suffix = Regex("(?:[arnmsktyzdc]lar|[rnmsk]ler|l[ae]r[il]|l[ae]r[il]n|iyor|iniz|inizi|imiz)$")

    /** Satır denetimlerinin sözcükleri ([isKnownWord]'ün kısa etiket listesi değişmez). */
    private val lineWords by lazy { known + menuWords }

    /** Satır yüksek güvenle Türkçe mi: en az bir Türkçe harf ve en az bir bilinen Türkçe sözcük. */
    fun isSure(text: String): Boolean {
        if (text.none { it in letters }) return false
        return PoolFilter.fold(text).any { word -> lineWords.any { PoolFilter.isClose(word, it) } }
    }

    /**
     * Türkçe harfleri yazı tanımada düz harfe dönmüş Türkçe satır mı ("Yakin zamanda olu...", "Bos alan", "EN COK
     * SATANLAR", "Konsol Depolama Alani", "Yeni ayllk oyunlarl kesfedin"): bilinen Türkçe sözcükler ya da Türkçe ekli
     * sözcükler ([suffix]) iki ve daha çok harfli sözcüklerin en az yarısı, en az ikisi ve en az biri İngilizcede olmayan
     * sözcük. Tek sözcüklü satır ("Kupalar", "Haberler") en az beş harfli ve İngilizcede olmayan bilinen ya da ekli sözcükse
     * Türkçedir. İçinde tek Türkçe sözcük geçen İngilizce satır çevrilir.
     */
    fun isFolded(text: String): Boolean {
        val folded = PoolFilter.fold(text)
        val plain = plainWords(text)
        var strong = 0
        var weak = 0
        var words = 0
        var only = ""
        for ((index, word) in folded.withIndex()) {
            if (word.length < 2 || word.none { it.isLetter() }) continue
            words++
            only = word
            if (word in weakWords) weak++
            else if (lineWords.any { PoolFilter.isClose(word, it) } ||
                (index < plain.size && plain[index].length >= 6 && suffix.containsMatchIn(plain[index]))) strong++
        }
        if (words == 1) return strong == 1 && only.length >= 5
        val hits = strong + weak
        return strong >= 1 && hits >= 2 && hits * 2 >= words
    }

    /**
     * [PoolFilter.fold] ile aynı sözcükler, harf eşlemesi olmadan (küçük harf, işaretsiz, ı → i): ek denetimi gerçek "l"
     * harfine bakar ("Premier", "Carrier" katlanınca "-ier" olur, Türkçe sayılmamalı).
     */
    private fun plainWords(text: String): List<String> {
        val lower = text.lowercase(java.util.Locale.ROOT).replace("ı", "i")
        val plain = java.text.Normalizer.normalize(lower, java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "")
        return plain.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
    }

    /** Tek sözcük bilinen bir Türkçe sözcük mü (harfleri düzleşmiş de olsa: "Bos", "cok", "yok"). */
    fun isTurkishWord(text: String): Boolean {
        val word = PoolFilter.fold(text).singleOrNull() ?: return false
        return word in weakWords || lineWords.any { PoolFilter.isClose(word, it) }
    }

    /**
     * Çeviri aslıyla aynı mı (ad, sayı, zaten Türkçe yazı): iki yan Türkçe harfleri düzleştirilip (ç → c, ğ → g, ı/İ → i,
     * ö → o, ş → s, ü → u), büyük/küçük harf ve yazı tanımanın l/ı karışıklığı gözetilmeden karşılaştırılır. Yazı tanımanın
     * düzleştirdiği "Bos alan"ı motor "Boş alan" diye döndürünce aynı yazı yanına yeniden çiziliyordu (#1443).
     */
    fun isUnchanged(source: String, translation: String): Boolean =
        TextMatch.isSimilar(PoolFilter.fold(source).joinToString(" "), PoolFilter.fold(translation).joinToString(" "), 0.90)

    /** Satır Türkçe mi ([isSure] ya da [isFolded]). */
    fun looksTurkish(text: String): Boolean = isSure(text) || isFolded(text)

    /**
     * Satır PS5'in oyun sırasında da çıkan bildirimi mi ([noticeWords]): "Uzaktan Oynama'yı kullanarak bağlandı.", "Kupa
     * kazanıldı!".
     */
    fun isConsoleNotice(text: String): Boolean =
        PoolFilter.fold(text).any { word -> noticeWords.any { PoolFilter.isClose(word, it) } }

    /** Ekranda en az bu kadar konsol arayüzü satırı ([consoleLines]) varsa ekran konsolun Türkçe arayüzüdür. */
    const val CONSOLE_SCREEN_LINES = 2

    /**
     * Okumanın konsolun Türkçe arayüzünden satırları: Türkçe ([looksTurkish]) ve oyun sırasında da çıkan bildirim olmayan
     * paragraflar (#1576). PS5'in Türkçe ana ekranında ("Oyunlar", "Medya içerikleri", "Tek Oyunculu", "Kaldığınız yerden
     * devam edin") oyun kartlarının İngilizce logoları ("BLACK", "WUKONG", "share factory", "PLAYROOM") Türkçe satırların
     * arasında okunup çevriliyor, ikiz kutuları ana ekranın öğelerini örtüyordu.
     */
    fun consoleLines(paragraphs: List<String>): Int = paragraphs.count { looksTurkish(it) && !isConsoleNotice(it) }
}
