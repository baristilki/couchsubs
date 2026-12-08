// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.translation

import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Telefonun kalıcı kısa günlüğü (files/ceviri.log; iPhone'da bu satırlar remoteplay.log ve altyazi.log'a gider). Logcat'in
 * halka tamponu Remote Play, yazı tanıma ve kod çözücü (Codec2) satırlarıyla yarım dakikada doluyor; "Günlüğü gönder"de
 * kopma anı görünmüyordu (#1461, CS-EE2VKK: logcat yalnız 13 sn). Buraya yazılanlar:
 * - motor hata durumu ve hizmetin sınır/kota/red yanıtının özeti (anahtar yazılmaz),
 * - [note] ile bağlantı ve sağlık satırları: PS5/PS4/Xbox oturum durumu, kopma nedeni, yeniden deneme ve geri gelme, TV
 *   bağlandı/koptu, ısı, bellek, Ekranı Karart, uygulama arka plana/öne geçti ve tüm `Backend.breadcrumb` satırları.
 *
 * Aynı satır (sayılar dışında) kısa aralıkla yinelenirse yazılmaz, sayılır ([RepeatCollapser]); dosya şişmez. Dosya
 * [MAX_BYTES]'ı geçince yarısı atılır. [file] verilmezse (testler) hiçbir şey yazılmaz.
 */
object TranslationLog {
    const val FILE_NAME = "ceviri.log"
    const val MAX_BYTES = 512 * 1024

    @Volatile var file: File? = null

    private val format = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US)
    private var collapser = RepeatCollapser()

    /** Birleştirme durumu sıfırlanır (testler). */
    internal fun reset() = synchronized(this) { collapser = RepeatCollapser() }

    /** Satırı yazar (yinelenen satırlar birleştirilir). */
    fun write(line: String, now: Date = Date()) {
        val target = file ?: return
        synchronized(this) {
            for (out in collapser.accept(line, now.time)) append(target, out, now)
        }
    }

    /** Bağlantı ve sağlık satırı ([write] ile aynı dosya, aynı birleştirme). */
    fun note(line: String, now: Date = Date()) = write(line, now)

    /** Sayılıp yazılmamış yinelemeler varsa özet satırı yazılır ("Günlüğü gönder" okumadan önce). */
    fun flush(now: Date = Date()) {
        val target = file ?: return
        synchronized(this) {
            collapser.pending()?.let { append(target, it, now) }
        }
    }

    private fun append(target: File, line: String, now: Date) {
        runCatching {
            if (target.length() > MAX_BYTES) {
                val text = target.readText()
                val keep = text.substring(text.length - MAX_BYTES / 2)
                target.writeText(keep.substringAfter('\n', keep))
            }
            target.appendText("[${format.format(now)}] $line\n")
        }
    }
}

/**
 * Sık yinelenen satırları birleştirir: sayıları dışında bir öncekiyle aynı olan satır [WINDOW_MS] içinde gelirse yazılmaz,
 * sayılır. Başka bir satır gelince (ya da pencere dolunca) önce "(üstteki satır N kez daha yinelendi; sonuncusu: …)" özeti,
 * sonra yeni satır yazılır. Saat ms (çağıran verir); iş parçacığı güvenliği çağıranda.
 */
class RepeatCollapser {
    private var lastKey: String? = null
    private var lastWrittenAt = 0L
    private var repeats = 0
    private var lastRepeat: String? = null
    private var written: String? = null

    /** Yazılacak satırlar (boş: satır sayıldı, yazılmadı). */
    fun accept(line: String, nowMs: Long): List<String> {
        val key = keyOf(line)
        if (key == lastKey && nowMs - lastWrittenAt in 0 until WINDOW_MS) {
            repeats++
            lastRepeat = line
            return emptyList()
        }
        val out = ArrayList<String>(2)
        pending()?.let { out += it }
        out += line
        lastKey = key
        lastWrittenAt = nowMs
        written = line
        return out
    }

    /** Sayılmış yinelemelerin özeti (yoksa null); sayaç sıfırlanır. */
    fun pending(): String? {
        if (repeats == 0) return null
        val last = lastRepeat
        val text = "(üstteki satır ${WINDOW_MS / 1000} sn içinde $repeats kez daha yinelendi" +
            (if (last != null && last != written) "; sonuncusu: $last" else "") + ")"
        repeats = 0
        lastRepeat = null
        return text
    }

    companion object {
        const val WINDOW_MS = 60_000L
        private val digits = Regex("""\d+""")
        fun keyOf(line: String) = digits.replace(line, "#")
    }
}
