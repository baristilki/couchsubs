// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.remoteplay

/** Konsol türü: PS5 ya da PS4 (PS4 Pro dahil). Mac/iPhone `ConsoleKind`, Windows `ConsoleKind` ile aynı kural. */
enum class ConsoleKind(val displayName: String, val genitive: String, internal val nativeBit: Int) {
    PS5("PS5", "PS5'in", 1),
    PS4("PS4", "PS4'ün", 2);

    companion object {
        /** Kurulumdaki arama ikisini de bulur; kayıtlı konsol yalnız kendi türüyle aranır. */
        val ALL = listOf(PS5, PS4)

        /** Yerel aramanın tür bitleri (couchsubs-jni.c: 1 PS5, 2 PS4). */
        fun nativeMask(kinds: Collection<ConsoleKind>): Int = kinds.fold(0) { mask, kind -> mask or kind.nativeBit }
    }
}

/**
 * libchiaki'nin konsol hedefi (`ChiakiTarget`): kayıtta ve oturumda hangi protokol sürümünün kullanılacağı. Değerler chiaki'nin
 * sayılarıyla aynıdır (common.h). Keşif yanıtındaki `system-version`'dan `chiaki_discovery_host_system_version_target` ile aynı
 * eşlemeyle seçilir. PS4 7.0 öncesi kayıt PSN çevrimiçi kimliği ister; uygulama yalnız hesap kimliğini bilir, o sürümler
 * desteklenmez.
 */
object ConsoleTarget {
    const val PS4_UNKNOWN = 0
    const val PS4_8 = 800
    const val PS4_9 = 900
    const val PS4_10 = 1000
    const val PS5_UNKNOWN = 1_000_000
    const val PS5_1 = 1_000_100

    /**
     * Keşif yanıtından hedef: PS5 her zaman [PS5_1]; PS4 sistem yazılımına göre (8.0 ve sonrası [PS4_10], 7.x [PS4_9], daha
     * eski [PS4_8]; sürüm bilinmiyorsa en yenisi, oturum sürümü PS4'le kendisi uzlaşır).
     */
    fun from(kind: ConsoleKind, systemVersion: String?): Int {
        if (kind == ConsoleKind.PS5) return PS5_1
        val version = systemVersion?.trim()?.takeWhile { it in '0'..'9' }?.toIntOrNull() ?: 0
        return when {
            version <= 0 -> PS4_10
            version >= 8_000_000 -> PS4_10
            version >= 7_000_000 -> PS4_9
            else -> PS4_8
        }
    }

    fun kindOf(target: Int): ConsoleKind = if (target >= PS5_UNKNOWN) ConsoleKind.PS5 else ConsoleKind.PS4
}
