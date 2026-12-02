// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

/**
 * "Ekranı Karart" (#1584): çeviri sürerken ekran açık kalır ama siyaha döner. Android ekran kapanınca uygulamayı durdurur,
 * Wi-Fi güç tasarrufuna geçer, konsol bağlantısı kopabilir; karartılmış ekranda çeviri, TV'ye gönderim ve ses aynen sürer,
 * pil ve ısı azalır, karanlık odada ışık yapmaz. Pencere parlaklığı en aza iner (önceki pencere değeri saklanır, açılınca
 * geri gelir), ekran açık tutulur, sistem çubukları gizlenir.
 *
 * Bu sınıf yalnız durumu tutar. Karartma yalnız çeviri sürerken olur. Ekran dokununca, çeviri durunca ya da uygulama arka
 * plana geçince açılır. "Çeviri Başlayınca Ekranı Karart" açıksa oturumda görüntü ilk geldiğinde bir kez kendiliğinden
 * kararır; kullanıcı açtıysa yeniden bağlanmada tekrar kararmaz. iPhone/Mac `ScreenDimmer.swift` ve Windows
 * `ScreenDimmer.cs` ile aynı kural ve aynı günlük satırları.
 */
class ScreenDimmer {
    /** Ekranın neden açıldığı (günlük satırında yazar). */
    enum class WakeReason(val logName: String) {
        TOUCH("dokunuldu"),
        TRANSLATION_STOPPED("çeviri durdu"),
        BACKGROUND("uygulama arka plana geçti"),
    }

    /** Ekran açıldı: karartmadan önceki pencere parlaklığı (okunamadıysa null) ve günlük satırı. */
    data class Wake(val brightness: Float?, val reason: WakeReason) {
        val logLine: String get() = "ekran açıldı (${reason.logName})"
    }

    /** "Dokununca açılır" yazısının yeri (ekranın payı, 0…1). OLED'de aynı yer hep yanmasın diye her karartmada değişir. */
    data class HintSpot(val x: Double, val y: Double)

    companion object {
        /** Karartılınca pencere parlaklığı (0 bazı telefonlarda "varsayılan" sayılıyor; en düşük güvenli değer). */
        const val DIMMED_BRIGHTNESS = 0.01f
        /** Yazı bu kadar milisaniye görünür, sonra solar. */
        const val HINT_MS = 4_000L
        val HINT_SPOTS = listOf(
            HintSpot(0.5, 0.5), HintSpot(0.3, 0.3), HintSpot(0.7, 0.7), HintSpot(0.7, 0.3), HintSpot(0.3, 0.7),
            HintSpot(0.5, 0.2), HintSpot(0.5, 0.8),
        )

        /** Günlük satırı: "ekran karartıldı (elle)" ya da "ekran karartıldı (çeviri başlayınca)". */
        fun dimmedLine(automatic: Boolean): String = "ekran karartıldı (${if (automatic) "çeviri başlayınca" else "elle"})"

        /** Karartma yalnız altyazı bu telefonun ekranında gösterilmiyorsa anlamlı (yoksa altyazı da kararır). */
        fun allowedOnPhone(showsSubtitlesOnPhone: Boolean): Boolean = !showsSubtitlesOnPhone
    }

    var isDimmed = false
        private set
    /** Karartmadan önceki pencere parlaklığı; açılınca geri yüklenir. */
    var savedBrightness: Float? = null
        private set
    /** Bu oturumda kaç kez karartıldı. */
    var count = 0
        private set
    private var autoDimmed = false

    /** "Ekranı Karart" düğmesi. Çeviri sürmüyorsa ya da ekran zaten kararmışsa bir şey olmaz (false). */
    fun dim(brightness: Float?, translating: Boolean): Boolean {
        if (!translating || isDimmed) return false
        isDimmed = true
        savedBrightness = brightness
        count++
        return true
    }

    /** Görüntü geldi. "Çeviri Başlayınca Ekranı Karart" açıksa oturumda yalnız ilk seferde karartır. */
    fun streamingStarted(autoDim: Boolean, brightness: Float?): Boolean {
        if (!autoDim || autoDimmed) return false
        autoDimmed = true
        return dim(brightness, translating = true)
    }

    /** Ekran açılır; kararmamışsa null. Çeviri durunca kendiliğinden karartma da sıfırlanır. */
    fun wake(reason: WakeReason): Wake? {
        if (reason == WakeReason.TRANSLATION_STOPPED) autoDimmed = false
        if (!isDimmed) return null
        isDimmed = false
        val brightness = savedBrightness
        savedBrightness = null
        return Wake(brightness, reason)
    }

    /** Bu karartmada yazının yeri. */
    val hintSpot: HintSpot get() = HINT_SPOTS[maxOf(0, count - 1) % HINT_SPOTS.size]
}
