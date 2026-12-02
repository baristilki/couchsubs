// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Yazı tanımanın Latin harfin yerine okuduğu, görünüşü aynı Kiril ve Yunan harfler ("Мар" → "Map", "Cop: С'mon…" →
/// "Cop: C'mon…"). Windows (LatinLookalikes.cs) ve Android (LatinLookalikes.kt) aynı tabloyu kullanır.
public enum LatinLookalikes {
    private static let map: [Character: Character] = [
        "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "Х": "X",
        "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "х": "x", "у": "y",
        "Α": "A", "Β": "B", "Ε": "E", "Ζ": "Z", "Η": "H", "Ι": "I", "Κ": "K", "Μ": "M", "Ν": "N", "Ο": "O", "Ρ": "P",
        "Τ": "T", "Υ": "Y", "Χ": "X", "ο": "o",
    ]

    /// Tablodaki her harf Latin karşılığıyla (menü etiketleri: bilinen İngilizce komut aranır, `UiCommands`).
    static func latin(_ text: String) -> String {
        String(text.map { map[$0] ?? $0 })
    }

    /// Altyazı satırı: harflerinin çoğu Latinse (Latin olmayan her harfe en az dört Latin harf) görünüşü aynı Kiril/Yunan
    /// harfler Latin karşılığına çevrilir; Rusça ya da Yunanca altyazıya dokunulmaz. Kayıt (GTA 6): "Cop: С'mon, move it!"
    /// satırındaki Kiril С yüzünden satır çevrilmiyordu.
    public static func fold(_ text: String) -> String {
        var latinLetters = 0, otherLetters = 0
        for character in text where character.isLetter {
            if let scalar = character.unicodeScalars.first, scalar.value < 0x250 { latinLetters += 1 } else { otherLetters += 1 }
        }
        guard otherLetters > 0, latinLetters >= 4 * otherLetters else { return text }
        return latin(text)
    }
}
