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
