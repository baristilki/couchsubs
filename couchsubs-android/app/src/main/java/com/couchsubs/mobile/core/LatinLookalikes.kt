// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

/**
 * Yazı tanımanın Latin harfin yerine okuduğu, görünüşü aynı Kiril ve Yunan harfler ("Мар" → "Map", "Cop: С'mon…" →
 * "Cop: C'mon…"). Mac/iPhone (LatinLookalikes.swift) ve Windows (LatinLookalikes.cs) aynı tabloyu kullanır.
 */
object LatinLookalikes {
    private val map = mapOf(
        'А' to 'A', 'В' to 'B', 'Е' to 'E', 'К' to 'K', 'М' to 'M', 'Н' to 'H', 'О' to 'O', 'Р' to 'P', 'С' to 'C',
        'Т' to 'T', 'Х' to 'X', 'а' to 'a', 'е' to 'e', 'о' to 'o', 'р' to 'p', 'с' to 'c', 'х' to 'x', 'у' to 'y',
        'Α' to 'A', 'Β' to 'B', 'Ε' to 'E', 'Ζ' to 'Z', 'Η' to 'H', 'Ι' to 'I', 'Κ' to 'K', 'Μ' to 'M', 'Ν' to 'N',
        'Ο' to 'O', 'Ρ' to 'P', 'Τ' to 'T', 'Υ' to 'Y', 'Χ' to 'X', 'ο' to 'o',
    )

    /** Tablodaki her harf Latin karşılığıyla (menü etiketleri: bilinen İngilizce komut aranır, [UiCommands]). */
    internal fun latin(text: String): String = text.map { map[it] ?: it }.joinToString("")

    /**
     * Altyazı satırı: harflerinin çoğu Latinse (Latin olmayan her harfe en az dört Latin harf) görünüşü aynı Kiril/Yunan
     * harfler Latin karşılığına çevrilir; Rusça ya da Yunanca altyazıya dokunulmaz. Kayıt (GTA 6): "Cop: С'mon, move it!"
     * satırındaki Kiril С yüzünden satır çevrilmiyordu.
     */
    fun fold(text: String): String {
        var latinLetters = 0
        var otherLetters = 0
        for (c in text) {
            if (!c.isLetter()) continue
            if (c.code < 0x250) latinLetters++ else otherLetters++
        }
        return if (otherLetters > 0 && latinLetters >= 4 * otherLetters) latin(text) else text
    }
}
