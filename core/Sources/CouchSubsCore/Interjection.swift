// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Yalnız ünlem ya da duygu sesinden oluşan altyazı satırı ("Hey!", "Oh.", "Uh...", "Mm-hmm.", "Oh, hey.", "Lucia: Hey!").
/// Böyle satır çeviri motoruna gitmez, oyun paketinde aranmaz; TV'de aslı gibi gösterilir (konuşan adı ayara göre korunur).
/// Motor "Hey!"i "Hey!", "Selam!", "Hey sen!" diye her seferinde başka çeviriyordu (#1576). Ünlemin yanında anlamlı söz varsa
/// ("Hey, wait up!", "Oh no, the cops!", "Ha! You missed.") satır normal çevrilir; "Yeah", "No", "Okay", "What?" gibi
/// anlamı olan sözcükler ünlem sayılmaz. Uzatılmış yazımlar ("Ohhh", "Hmmm", "Heyyy") ve gülme ("Hahaha") da ünlemdir.
/// Windows (Interjection.cs) ve Android (Interjection.kt) aynı kurallar; ortak deneme dosyası interjections.json.
public enum Interjection {
    /// Ünlemler; karşılaştırma art arda yinelenen harfler teke indirilerek yapılır ("Ohhh" = "oh", "Mm-hmm" = "m-hm").
    static let words: Set<String> = Set([
        "hey", "oh", "ooh", "ah", "aah", "uh", "um", "umm", "er", "erm", "hm", "hmm", "mm", "huh", "ugh", "whoa", "woah",
        "wow", "ow", "ouch", "sh", "shh", "psst", "aha", "oops", "whoops", "uh-huh", "mm-hmm", "mhm", "eh", "ha", "haha",
        "heh", "hehe", "phew", "yikes", "aw", "aww", "argh", "gah", "tsk", "hmph", "pfft",
    ].map(squeezed))
    /// Ünlem satırının en çok sözcüğü ve uzunluğu: daha uzunu ünlem dizisi değil, okuma çöpüdür.
    static let maxWords = 6
    static let maxLength = 60

    /// Satır (konuşan adı ayrıldıktan sonra) yalnız ünlemlerden mi oluşuyor.
    public static func isOnly(_ text: String) -> Bool {
        let body = SpeakerPrefix.split(text)?.body ?? text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.count <= maxLength, !body.contains(where: \.isNumber) else { return false }
        // Harf ve tire dışındaki her şey (noktalama, tırnak, kesme, üç nokta, uzun tire) ayraçtır.
        let spaced = String(body.lowercased().map { $0.isLetter || $0 == "-" ? $0 : " " })
        let tokens = spaced.split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty, tokens.count <= maxWords else { return false }
        return tokens.allSatisfy { isWord(squeezed($0)) }
    }

    private static func isWord(_ token: String) -> Bool {
        if words.contains(token) { return true }
        // Gülme: "hahaha", "hehehe".
        return token.count >= 4 && (isRepeat(token, of: "ha") || isRepeat(token, of: "he"))
    }

    private static func isRepeat(_ token: String, of unit: String) -> Bool {
        token.count % unit.count == 0 && String(repeating: unit, count: token.count / unit.count) == token
    }

    /// Art arda yinelenen harfler teke iner ("ohhh" → "oh", "mm-hmm" → "m-hm").
    static func squeezed(_ text: String) -> String {
        var result = ""
        for character in text where character != result.last { result.append(character) }
        return result
    }
}
