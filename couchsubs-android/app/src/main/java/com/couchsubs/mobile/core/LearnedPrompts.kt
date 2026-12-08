// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import kotlin.math.abs

/**
 * Tuş ipucu sayılmış yazılar ([ButtonPrompts.isPrompt]) hatırlanır; aynı ipucu tuş simgesi hiç okunmadan yeniden belirince
 * de altyazı gibi çevrilmez. Lies of P (#1576, beta.118): "✕ Investigate" ipucu kimi karede "(8) Investigate" (ipucu
 * sayılıp atılıyor), kimi karede simgesiz "Investigate" okunuyor ve çevriliyordu; ekipman ekranının tuş çubuğu da
 * simgeleri okunmayınca "Equip Unequip Switch Display", "Switch Display Rotate", "Equip Unequip L Rotate Characte" diye
 * çeviriye gidiyordu. Hatırlanan ipucunun sözcükleri (simge kalıntısı, düğme adı ve tek harf dışında) aynen okunursa
 * ("Investigate", "Open the door") ya da satırın en az iki sözcüğünün hepsi büyük harfle başlayıp hatırlanan ipucu
 * sözcüklerinden biriyse (kesik "Characte" ve bir harfi eksik "Equp" de sayılır) satır ipucudur. Cümle sonu noktalaması,
 * soru/ünlem, tırnak ve konuşan adı taşıyan satır ("Security guard: Open the door!") hiçbir zaman ipucu sayılmaz. Hat
 * sıfırlansa da unutulmaz (oyun aynı tuş çubuğunu her oturumda gösterir); en eskisi düşer. Mac/iPhone
 * (LearnedPrompts.swift) ve Windows (LearnedPrompts.cs) aynı kuralları uygular; ortak deneme: learned-prompts.json.
 */
class LearnedPrompts {
    private val phrases = mutableListOf<String>()
    private val words = mutableListOf<String>()

    /** Son [filter] çağrısında hatırlanan ipucunun okunuşu diye atılan satırlar (günlük için). */
    var removed: List<String> = emptyList()
        private set

    /**
     * Okumadan tuş ipuçlarını atar ([Reading.withoutButtonPrompts] ile aynı: simgesi bulunmuş satır kalır), atılan
     * ipuçlarını hatırlar ve hatırlanan ipucunun simgesiz okunuşunu da atar.
     */
    fun filter(reading: Reading): Reading {
        val dropped = mutableListOf<String>()
        val kept = mutableListOf<TextLine>()
        var prompts = 0
        for (line in reading.lines) {
            when {
                !line.icons.isNullOrEmpty() -> kept.add(line)
                ButtonPrompts.isPrompt(line.text) -> { learn(line.text); prompts++ }
                knows(line.text) -> { dropped.add(line.text); prompts++ }
                else -> kept.add(line)
            }
        }
        // Tuş çubuğunun üstünde kalan kesik sözcük ve simge kırıntısı ("vith", "engthen", "uip"; Elden Ring #1677) aynı
        // okumada ipucu atıldıysa altyazı değildir.
        if (prompts > 0) kept.removeAll { it.icons.isNullOrEmpty() && isCrumb(it.text) }
        removed = dropped
        return if (kept.size == reading.lines.size) reading else Reading(kept)
    }

    /** Satır ipucuysa hatırlar ve true döner; değilse hatırlanan ipucunun okunuşu mu (ortak deneme için). */
    fun drops(line: String): Boolean {
        if (ButtonPrompts.isPrompt(line)) {
            learn(line)
            return true
        }
        return knows(line)
    }

    /** Tuş ipucu sayılmış satırın sözcüklerini hatırlar. */
    fun learn(line: String) {
        val core = words(line)
        if (core.isEmpty() || core.size > 8) return
        val key = core.joinToString(" ") { it.lowercase() }
        phrases.remove(key)
        phrases.add(key)
        if (phrases.size > MAX_PHRASES) phrases.removeAt(0)
        for (word in core.map { it.lowercase() }.filter { it.length >= 3 }) {
            words.remove(word)
            words.add(word)
            if (words.size > MAX_WORDS) words.removeAt(0)
        }
    }

    /** Satır hatırlanan bir ipucunun simgesiz okunuşu mu. */
    fun knows(line: String): Boolean {
        if (phrases.isEmpty() || line.any { it in "!?\"“”:" } || SubtitleStabilizer.endsSentence(line) ||
            SpeakerPrefix.split(line) != null) return false
        val core = words(line)
        if (core.isEmpty() || core.size > 8) return false
        if (core.joinToString(" ") { it.lowercase() } in phrases) return true
        return core.size >= 2 && core.all { it[0].isUpperCase() && isKnownWord(it.lowercase()) }
    }

    /** Hatırlanan ipucu sözcüğü mü: aynısı, kesik hali (en az beş harf: "characte") ya da bir harf farklısı (en az dört harf: "equp"). */
    private fun isKnownWord(word: String) = words.any { known ->
        known == word || (word.length >= 5 && known.startsWith(word)) ||
            (word.length >= 4 && known.length >= 4 && oneEdit(word, known))
    }

    /** Hatırlanan ipuçlarını unutur. */
    fun clear() {
        phrases.clear()
        words.clear()
        removed = emptyList()
    }

    companion object {
        /** En çok bu kadar ipucu hatırlanır (en eskisi düşer). */
        const val MAX_PHRASES = 64
        /** En çok bu kadar ipucu sözcüğü hatırlanır (en eskisi düşer). */
        const val MAX_WORDS = 128

        /** İki sözcük arasında en çok bir harf eklenmiş, silinmiş ya da değişmiş mi ("equp" / "equip"). */
        internal fun oneEdit(first: String, second: String): Boolean {
            if (abs(first.length - second.length) > 1) return false
            val (a, b) = if (first.length > second.length) second to first else first to second
            var i = 0
            var j = 0
            var edits = 0
            while (i < a.length && j < b.length) {
                if (a[i] == b[j]) {
                    i++
                    j++
                    continue
                }
                if (++edits > 1) return false
                if (a.length == b.length) i++
                j++
            }
            return edits + (b.length - j) + (a.length - i) <= 1
        }

        /** Tek başına okunmuş kırıntı: tek sözcük, yalnız küçük harf, en çok sekiz harf ("vith", "engthen", "ip"). */
        internal fun isCrumb(text: String): Boolean {
            val core = text.trim()
            return core.length in 1..8 && core.all { it.isLetter() && it.isLowerCase() }
        }

        /**
         * İpucunun sözcükleri: tuş simgesi kalıntısı ("(8)", "X'"), düğme adı ("R3"), tek harf ve harfsiz parça dışındaki
         * sözcüklerin harfleri ("Characte", "Investigate").
         */
        internal fun words(line: String): List<String> =
            ButtonPrompts.withoutColonGlyphs(line).split(Regex("\\s+")).filter { it.isNotEmpty() }.mapNotNull { token ->
                if (ButtonPrompts.isButtonName(token) || ButtonPrompts.isGlyphRemnant(token)) return@mapNotNull null
                val letters = token.filter { it.isLetter() }
                if (letters.length < 2) null else letters
            }
    }
}
