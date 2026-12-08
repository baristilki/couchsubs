// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Tuş ipucu sayılmış yazılar (`ButtonPrompts.isPrompt`) hatırlanır; aynı ipucu tuş simgesi hiç okunmadan yeniden belirince
/// de altyazı gibi çevrilmez. Lies of P (#1576, beta.118): "✕ Investigate" ipucu kimi karede "(8) Investigate" (ipucu
/// sayılıp atılıyor), kimi karede simgesiz "Investigate" okunuyor ve çevriliyordu; ekipman ekranının tuş çubuğu da
/// simgeleri okunmayınca "Equip Unequip Switch Display", "Switch Display Rotate", "Equip Unequip L Rotate Characte" diye
/// çeviriye gidiyordu. Hatırlanan ipucunun sözcükleri (simge kalıntısı, düğme adı ve tek harf dışında) aynen okunursa
/// ("Investigate", "Open the door") ya da satırın en az iki sözcüğünün hepsi büyük harfle başlayıp hatırlanan ipucu
/// sözcüklerinden biriyse (kesik "Characte" ve bir harfi eksik "Equp" de sayılır) satır ipucudur. Cümle sonu noktalaması,
/// soru/ünlem, tırnak ve konuşan adı taşıyan satır ("Security guard: Open the door!") hiçbir zaman ipucu sayılmaz. Hat
/// sıfırlansa da unutulmaz (oyun aynı tuş çubuğunu her oturumda gösterir); en eskisi düşer. Windows (LearnedPrompts.cs) ve
/// Android (LearnedPrompts.kt) aynı kuralları uygular; ortak deneme: learned-prompts.json.
public struct LearnedPrompts: Sendable {
    /// En çok bu kadar ipucu hatırlanır (en eskisi düşer).
    public static let maxPhrases = 64
    /// En çok bu kadar ipucu sözcüğü hatırlanır (en eskisi düşer).
    public static let maxWords = 128

    private var phrases: [String] = []
    private var words: [String] = []

    /// Son `filter` çağrısında hatırlanan ipucunun okunuşu diye atılan satırlar (günlük için).
    public private(set) var removed: [String] = []

    public init() {}

    /// Okumadan tuş ipuçlarını atar (`Reading.withoutButtonPrompts` ile aynı: simgesi bulunmuş satır kalır), atılan
    /// ipuçlarını hatırlar ve hatırlanan ipucunun simgesiz okunuşunu da atar.
    public mutating func filter(_ reading: Reading) -> Reading {
        var dropped: [String] = []
        var kept: [TextLine] = []
        var prompts = 0
        for line in reading.lines {
            if !(line.icons ?? []).isEmpty {
                kept.append(line)
            } else if ButtonPrompts.isPrompt(line.text) {
                learn(line.text)
                prompts += 1
            } else if knows(line.text) {
                dropped.append(line.text)
                prompts += 1
            } else {
                kept.append(line)
            }
        }
        // Tuş çubuğunun üstünde kalan kesik sözcük ve simge kırıntısı ("vith", "engthen", "uip"; Elden Ring #1677) aynı
        // okumada ipucu atıldıysa altyazı değildir.
        if prompts > 0 { kept.removeAll { ($0.icons ?? []).isEmpty && Self.isCrumb($0.text) } }
        removed = dropped
        return kept.count == reading.lines.count ? reading : Reading(lines: kept)
    }

    /// Satır ipucuysa hatırlar ve true döner; değilse hatırlanan ipucunun okunuşu mu (ortak deneme için).
    public mutating func drops(_ line: String) -> Bool {
        if ButtonPrompts.isPrompt(line) {
            learn(line)
            return true
        }
        return knows(line)
    }

    /// Tuş ipucu sayılmış satırın sözcüklerini hatırlar.
    public mutating func learn(_ line: String) {
        let core = Self.words(line)
        guard !core.isEmpty, core.count <= 8 else { return }
        let key = core.map { $0.lowercased() }.joined(separator: " ")
        phrases.removeAll { $0 == key }
        phrases.append(key)
        if phrases.count > Self.maxPhrases { phrases.removeFirst() }
        for word in core.map({ $0.lowercased() }) where word.count >= 3 {
            words.removeAll { $0 == word }
            words.append(word)
            if words.count > Self.maxWords { words.removeFirst() }
        }
    }

    /// Satır hatırlanan bir ipucunun simgesiz okunuşu mu.
    public func knows(_ line: String) -> Bool {
        guard !phrases.isEmpty, !line.contains(where: { "!?\"“”:".contains($0) }), !SubtitleStabilizer.endsSentence(line),
              SpeakerPrefix.split(line) == nil else { return false }
        let core = Self.words(line)
        guard !core.isEmpty, core.count <= 8 else { return false }
        if phrases.contains(core.map { $0.lowercased() }.joined(separator: " ")) { return true }
        return core.count >= 2 && core.allSatisfy { $0.first?.isUppercase == true && isKnownWord($0.lowercased()) }
    }

    /// Hatırlanan ipucu sözcüğü mü: aynısı, kesik hali (en az beş harf: "characte") ya da bir harf farklısı (en az dört
    /// harf: "equp").
    private func isKnownWord(_ word: String) -> Bool {
        words.contains { known in
            known == word || (word.count >= 5 && known.hasPrefix(word))
                || (word.count >= 4 && known.count >= 4 && Self.oneEdit(word, known))
        }
    }

    /// İki sözcük arasında en çok bir harf eklenmiş, silinmiş ya da değişmiş mi ("equp" / "equip").
    static func oneEdit(_ first: String, _ second: String) -> Bool {
        var a = Array(first), b = Array(second)
        guard abs(a.count - b.count) <= 1 else { return false }
        if a.count > b.count { swap(&a, &b) }
        var i = 0, j = 0, edits = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                i += 1
                j += 1
                continue
            }
            edits += 1
            if edits > 1 { return false }
            if a.count == b.count { i += 1 }
            j += 1
        }
        return edits + (b.count - j) + (a.count - i) <= 1
    }

    /// İpucunun sözcükleri: tuş simgesi kalıntısı ("(8)", "X'"), düğme adı ("R3"), tek harf ve harfsiz parça dışındaki
    /// sözcüklerin harfleri ("Characte", "Investigate").
    static func words(_ line: String) -> [String] {
        ButtonPrompts.withoutColonGlyphs(line).split(whereSeparator: \.isWhitespace).map(String.init).compactMap { token in
            if ButtonPrompts.isButtonName(token) || ButtonPrompts.isGlyphRemnant(token) { return nil }
            let letters = String(token.filter(\.isLetter))
            return letters.count < 2 ? nil : letters
        }
    }

    /// Tek başına okunmuş kırıntı: tek sözcük, yalnız küçük harf, en çok sekiz harf ("vith", "engthen", "ip").
    static func isCrumb(_ text: String) -> Bool {
        let core = text.trimmingCharacters(in: .whitespaces)
        return (1...8).contains(core.count) && core.allSatisfy { $0.isLetter && $0.isLowercase }
    }

    /// Hatırlanan ipuçlarını unutur.
    public mutating func clear() {
        phrases = []
        words = []
        removed = []
    }
}
