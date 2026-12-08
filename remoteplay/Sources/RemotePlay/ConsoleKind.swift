// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Konsol türü: PS5 ya da PS4 (PS4 Pro dahil). Windows `ConsoleKind`, Android `ConsoleKind` ile aynı kural.
public enum ConsoleKind: String, Codable, CaseIterable, Sendable {
    case ps5 = "PS5"
    case ps4 = "PS4"

    /// Kurulumdaki arama ikisini de bulur; kayıtlı konsol yalnız kendi türüyle aranır (PS5'te ağa giden paket aynı kalır).
    public static let all: [ConsoleKind] = [.ps5, .ps4]

    /// Kullanıcıya ve günlüğe yazılan ad.
    public var displayName: String { rawValue }

    /// İyelik eki ile ad ("PS5'in", "PS4'ün"); günlük satırları için.
    public var genitive: String { self == .ps5 ? "PS5'in" : "PS4'ün" }

    /// Konsolun adını taşıyan durum metni (bağlanıyor, ulaşılamıyor, kopma nedenleri; TV notu) bu konsolun adıyla (#1648).
    /// Metinler PS5 için yazılı; PS4'te ad ve Türkçe ekleri uyarlanır ("PS5'in" → "PS4'ün", "PS5'i" → "PS4'ü"; "'e", "'te",
    /// "'ten" aynı kalır). Windows `ConsoleNames.Named`, Android `ConsoleKind.named` ile aynı kural.
    public func named(_ text: String) -> String {
        guard self == .ps4 else { return text }
        return text
            .replacingOccurrences(of: "PS5'in(?!\\p{L})", with: "PS4'ün", options: .regularExpression)
            .replacingOccurrences(of: "PS5'i(?!\\p{L})", with: "PS4'ü", options: .regularExpression)
            .replacingOccurrences(of: "PS5", with: "PS4")
    }

    /// Türü bilinmeyen konsol için PS5 metni (elle yazılan adres yanıt vermedi, tür "Otomatik"; #1672): "PS5'i eşle" →
    /// "Konsolu eşle", "PS5 yanıt vermedi" → "Konsol yanıt vermedi", "the PS5" → "the console". "PS5 / PS4" olduğu gibi
    /// kalır. Windows `ConsoleNames.Neutral`, Android `ConsoleKind.neutral` ile aynı kural.
    public static func neutral(_ text: String) -> String {
        let keep = "\u{1}"
        var out = text.replacingOccurrences(of: "PS5 / PS4", with: keep)
        let turkish = out.contains { "çğıöşüÇĞİÖŞÜ".contains($0) }
        for (from, to) in [("PS5'teki", "konsoldaki"), ("PS5'ten", "konsoldan"), ("PS5'te", "konsolda"), ("PS5'in", "konsolun"),
                           ("PS5'le", "konsolla"), ("PS5'i", "konsolu"), ("PS5'e", "konsola")] {
            out = out.replacingOccurrences(of: NSRegularExpression.escapedPattern(for: from) + "(?!\\p{L})", with: to,
                                           options: .regularExpression)
        }
        out = out.replacingOccurrences(of: "PS5's", with: "console's")
            .replacingOccurrences(of: "PS5", with: turkish ? "konsol" : "console")
        // Cümle başındaki ad büyük harfle.
        for word in ["konsol", "console"] {
            let capital = word.prefix(1).uppercased() + word.dropFirst()
            out = out.replacingOccurrences(of: "(^|[.!?:]\\s+)" + word, with: "$1" + capital, options: .regularExpression)
        }
        return out.replacingOccurrences(of: keep, with: "PS5 / PS4")
    }

    /// `kind` biliniyorsa onun adıyla (`named`), bilinmiyorsa (nil) nötr (`neutral`).
    public static func label(_ kind: ConsoleKind?, _ text: String) -> String { kind?.named(text) ?? neutral(text) }
}

/// libchiaki'nin konsol hedefi (`ChiakiTarget`): kayıtta ve oturumda hangi protokol sürümünün kullanılacağı.
///
/// Değerler chiaki'nin `ChiakiTarget` sayılarıyla aynıdır (common.h). Keşif yanıtındaki `system-version`'dan
/// `chiaki_discovery_host_system_version_target` ile aynı eşlemeyle seçilir (o işlev sürüm yoksa çöküyor; burada yok
/// sayılır). PS4 7.0 öncesi kayıt PSN çevrimiçi kimliği ister; uygulama yalnız hesap kimliğini bilir, o sürümler
/// desteklenmez (oturum yine de denenir).
public enum ConsoleTarget {
    public static let ps4Unknown = 0
    public static let ps4v8 = 800
    public static let ps4v9 = 900
    public static let ps4v10 = 1000
    public static let ps5Unknown = 1_000_000
    public static let ps5v1 = 1_000_100

    /// Keşif yanıtından hedef: PS5 her zaman `ps5v1` (uygulama bugüne dek hep bunu kullandı); PS4 sistem yazılımına göre
    /// (8.0 ve sonrası `ps4v10`, 7.x `ps4v9`, daha eski `ps4v8`; sürüm bilinmiyorsa en yenisi, oturum sürümü PS4'le
    /// kendisi uzlaşır).
    public static func from(kind: ConsoleKind, systemVersion: String?) -> Int {
        if kind == .ps5 { return ps5v1 }
        let digits = systemVersion?.trimmingCharacters(in: .whitespaces).prefix { $0.isASCII && $0.isNumber } ?? ""
        guard let version = Int(digits), version > 0 else { return ps4v10 }
        if version >= 8_000_000 { return ps4v10 }
        if version >= 7_000_000 { return ps4v9 }
        return ps4v8
    }

    public static func kind(of target: Int) -> ConsoleKind { target >= ps5Unknown ? .ps5 : .ps4 }

    /// Keşif yanıtındaki protokol sürümünden tür (`chiaki_discovery_host_is_ps5` ile aynı): PS5 "00030010" bildirir,
    /// gerisi PS4'tür (PS4 "00020020").
    public static func kind(protocolVersion: String?) -> ConsoleKind { protocolVersion == "00030010" ? .ps5 : .ps4 }
}
