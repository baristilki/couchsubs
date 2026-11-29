// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.translation

import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Çevrimiçi çevirinin kalıcı kısa günlüğü (files/ceviri.log; iPhone'da bu satırlar altyazi.log'a gider). Logcat'in halka
 * tamponu Remote Play ve yazı tanıma satırlarıyla yarım dakikada dolduğu için "Gemini çeviremedi" uyarısının nedeni
 * paylaşılan günlükte kalmıyordu (#1461). Yalnız motor hata durumu ve hizmetin sınır/kota/red yanıtının özeti yazılır;
 * anahtar yazılmaz. Dosya [MAX_BYTES]'ı geçince yarısı atılır. [file] verilmezse (testler) hiçbir şey yazılmaz.
 */
object TranslationLog {
    const val FILE_NAME = "ceviri.log"
    const val MAX_BYTES = 64 * 1024

    @Volatile var file: File? = null

    private val format = SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US)

    fun write(line: String, now: Date = Date()) {
        val target = file ?: return
        synchronized(this) {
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
}
