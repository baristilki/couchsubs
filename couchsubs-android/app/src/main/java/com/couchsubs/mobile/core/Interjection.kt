// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

/**
 * Yalnız ünlem ya da duygu sesinden oluşan altyazı satırı ("Hey!", "Oh.", "Uh...", "Mm-hmm.", "Oh, hey.", "Lucia: Hey!").
 * Böyle satır çeviri motoruna gitmez, oyun paketinde aranmaz; TV'de aslı gibi gösterilir (konuşan adı ayara göre korunur).
 * Motor "Hey!"i "Hey!", "Selam!", "Hey sen!" diye her seferinde başka çeviriyordu (#1576). Ünlemin yanında anlamlı söz varsa
 * ("Hey, wait up!", "Oh no, the cops!", "Ha! You missed.") satır normal çevrilir; "Yeah", "No", "Okay", "What?" gibi
 * anlamı olan sözcükler ünlem sayılmaz. Uzatılmış yazımlar ("Ohhh", "Hmmm", "Heyyy") ve gülme ("Hahaha") da ünlemdir.
 * Windows (Interjection.cs) ve Mac/iPhone (Interjection.swift) aynı kurallar; ortak deneme dosyası interjections.json.
 */
object Interjection {
    /** Ünlemler; karşılaştırma art arda yinelenen harfler teke indirilerek yapılır ("Ohhh" = "oh", "Mm-hmm" = "m-hm"). */
    internal val WORDS: Set<String> = listOf(
        "hey", "oh", "ooh", "ah", "aah", "uh", "um", "umm", "er", "erm", "hm", "hmm", "mm", "huh", "ugh", "whoa", "woah",
        "wow", "ow", "ouch", "sh", "shh", "psst", "aha", "oops", "whoops", "uh-huh", "mm-hmm", "mhm", "eh", "ha", "haha",
        "heh", "hehe", "phew", "yikes", "aw", "aww", "argh", "gah", "tsk", "hmph", "pfft",
    ).map(::squeezed).toSet()

    /** Ünlem satırının en çok sözcüğü ve uzunluğu: daha uzunu ünlem dizisi değil, okuma çöpüdür. */
    internal const val MAX_WORDS = 6
    internal const val MAX_LENGTH = 60

    /** Satır (konuşan adı ayrıldıktan sonra) yalnız ünlemlerden mi oluşuyor. */
    fun isOnly(text: String): Boolean {
        val body = SpeakerPrefix.split(text)?.body ?: text.trim()
        if (body.isEmpty() || body.length > MAX_LENGTH || body.any { it.isDigit() }) return false
        // Harf ve tire dışındaki her şey (noktalama, tırnak, kesme, üç nokta, uzun tire) ayraçtır.
        val spaced = body.lowercase().map { if (it.isLetter() || it == '-') it else ' ' }.joinToString("")
        val tokens = spaced.split(' ').map { it.trim('-') }.filter { it.isNotEmpty() }
        if (tokens.isEmpty() || tokens.size > MAX_WORDS) return false
        return tokens.all { isWord(squeezed(it)) }
    }

    private fun isWord(token: String): Boolean {
        if (token in WORDS) return true
        // Gülme: "hahaha", "hehehe".
        return token.length >= 4 && (isRepeat(token, "ha") || isRepeat(token, "he"))
    }

    private fun isRepeat(token: String, unit: String) =
        token.length % unit.length == 0 && unit.repeat(token.length / unit.length) == token

    /** Art arda yinelenen harfler teke iner ("ohhh" → "oh", "mm-hmm" → "m-hm"). */
    internal fun squeezed(text: String): String {
        val result = StringBuilder()
        for (c in text) if (result.isEmpty() || result.last() != c) result.append(c)
        return result.toString()
    }
}
