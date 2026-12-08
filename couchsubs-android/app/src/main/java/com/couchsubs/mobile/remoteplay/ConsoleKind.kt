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

        private val ps5Genitive = Regex("PS5'in(?!\\p{L})")
        private const val TURKISH_LETTERS = "çğıöşüÇĞİÖŞÜ"
        /** Türü bilinmeyen konsolun Türkçe ekli adları (uzun ek önce). */
        private val neutralSuffixes = listOf("PS5'teki" to "konsoldaki", "PS5'ten" to "konsoldan", "PS5'te" to "konsolda",
            "PS5'in" to "konsolun", "PS5'le" to "konsolla", "PS5'i" to "konsolu", "PS5'e" to "konsola")
            .map { (from, to) -> Regex(Regex.escape(from) + "(?!\\p{L})") to to }
        private val sentenceStart = Regex("(^|[.!?:]\\s+)(konsol|console)")

        /**
         * Türü bilinmeyen konsol için PS5 metni (elle yazılan adres yanıt vermedi, tür "Otomatik"; #1672): "PS5'i eşle" →
         * "Konsolu eşle", "PS5 yanıt vermedi" → "Konsol yanıt vermedi", "the PS5" → "the console". "PS5 / PS4" olduğu gibi
         * kalır. Mac/iPhone `ConsoleKind.neutral`, Windows `ConsoleNames.Neutral` ile aynı kural.
         */
        fun neutral(text: String): String {
            val keep = "\u0000"
            var out = text.replace("PS5 / PS4", keep)
            val turkish = out.any { it in TURKISH_LETTERS }
            for ((pattern, word) in neutralSuffixes) out = out.replace(pattern, word)
            out = out.replace("PS5's", "console's").replace("PS5", if (turkish) "konsol" else "console")
            out = out.replace(sentenceStart) { it.groupValues[1] + it.groupValues[2].replaceFirstChar { c -> c.uppercaseChar() } }
            return out.replace(keep, "PS5 / PS4")
        }

        /** [kind] biliniyorsa onun adıyla ([named]), bilinmiyorsa (null) nötr ([neutral]). */
        fun label(kind: ConsoleKind?, text: String): String = kind?.named(text) ?: neutral(text)
        private val ps5Accusative = Regex("PS5'i(?!\\p{L})")
    }

    /**
     * Konsolun adını taşıyan durum metni (bağlanıyor, ulaşılamıyor, kopma nedenleri; TV notu) bu konsolun adıyla (#1648).
     * Metinler PS5 için yazılı; PS4'te ad ve Türkçe ekleri uyarlanır ("PS5'in" → "PS4'ün", "PS5'i" → "PS4'ü"; "'e", "'te",
     * "'ten" aynı kalır). Mac/iPhone `ConsoleKind.named`, Windows `ConsoleNames.Named` ile aynı kural.
     */
    fun named(text: String): String = when (this) {
        PS5 -> text
        PS4 -> text.replace(ps5Genitive, "PS4'ün").replace(ps5Accusative, "PS4'ü").replace("PS5", "PS4")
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
