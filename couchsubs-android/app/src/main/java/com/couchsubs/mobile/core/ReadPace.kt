// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

/**
 * Telefonda altyazı okumasının (yazı tanıma) sıklığı; telefon ısınınca seyrekleşir. X'te iki kullanıcı çeviri sürerken
 * telefonun kasıp ısındığını bildirdi. Android en çok saniyede 5 okuyordu ama ısıya bakmıyordu; iPhone'da hiç sınır yoktu.
 * - Isı normal ya da orta: saniyede en çok 5 okuma ([BASE_INTERVAL_MS]).
 * - Isı yüksek (`THERMAL_STATUS_SEVERE`, iOS `.serious`): saniyede 2 ([HOT_INTERVAL_MS]).
 * - Isı kritik (`THERMAL_STATUS_CRITICAL` ve üstü, iOS `.critical`): saniyede 1 ([CRITICAL_INTERVAL_MS]).
 * Isı basamağı SessionHealth.thermalLevel ile aynıdır (0 normal, 1 orta, 2 yüksek, 3 kritik). Mac/iPhone: ReadPace.swift.
 */
object ReadPace {
    const val BASE_INTERVAL_MS = 200L
    const val HOT_INTERVAL_MS = 500L
    const val CRITICAL_INTERVAL_MS = 1000L

    /** Isı basamağına göre iki okuma arasındaki en kısa süre (milisaniye). */
    fun intervalMs(thermal: Int): Long = when {
        thermal < 2 -> BASE_INTERVAL_MS
        thermal == 2 -> HOT_INTERVAL_MS
        else -> CRITICAL_INTERVAL_MS
    }

    /** Sonraki okumaya kalan süre (ms); 0 ise hemen okunur. [last]: son okumanın başladığı an (yoksa null). Saat geri gittiyse beklenmez. */
    fun waitMs(now: Long, last: Long?, thermal: Int): Long {
        if (last == null || now < last) return 0
        return maxOf(0L, intervalMs(thermal) - (now - last))
    }

    /**
     * Isı basamağı değişti ya da uygulama öne döndü: günlükteki tanı satırı. [backgroundSeconds]: uygulama şu an (ya da az önce)
     * bu kadar süredir arka planda; null ise önde.
     * "ısı yüksek; okuma saniyede en çok 2; arka planda 12 dk 5 sn; oturum 40 dk"
     */
    fun thermalLine(thermal: Int, backgroundSeconds: Long?, sessionMinutes: Long): String {
        val perSecond = 1000 / intervalMs(thermal)
        val name = when {
            thermal < 1 -> "normal"
            thermal == 1 -> "orta"
            thermal == 2 -> "yüksek"
            else -> "kritik"
        }
        val away = if (backgroundSeconds == null) "uygulama önde" else {
            val seconds = maxOf(0L, backgroundSeconds)
            "arka planda " + if (seconds >= 60) "${seconds / 60} dk ${seconds % 60} sn" else "$seconds sn"
        }
        return "ısı $name; okuma saniyede en çok $perSecond; $away; oturum ${maxOf(0L, sessionMinutes)} dk"
    }
}
