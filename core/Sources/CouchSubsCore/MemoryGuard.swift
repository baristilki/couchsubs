// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Telefon uygulamasının bellek koruması (iPhone 1.0.14, #1488, #1490, #1492, #1494: GTA 6 telefon çevirisi açıkken bellek
/// birkaç dakikada sistemin sınırına çıkıyor, iOS uygulamayı kapatıyordu). Bellek uyarısı gelince ya da bellek sınırın
/// `share` payını geçince: önbellekler boşaltılır, telefon araması birkaç saniye seyrekleşir, kare işleme kısalır (her
/// `frameStride`. kare işlenir). Çeviri kesilmez; davranış yalnız bellek sınırdayken değişir. Android aynı kural ve aynı
/// metin (`MemoryGuard.kt`).
public struct MemoryGuard: Sendable {
    /// Sınırın bu payı geçilince koruma devreye girer (sınır: ayak izi + sistemin daha verebileceği bellek).
    public static let share = 0.6
    /// Uyarıdan ya da eşik aşımından sonra telefon aramasının ve kare işlemenin seyrek kaldığı süre.
    public static let sparseMs = 5_000
    /// Seyrekken telefon aramasının aralığı bu kadar katına çıkar.
    public static let phoneSlowdown = 3
    /// Seyrekken her bu kadar kareden biri işlenir.
    public static let frameStride = 2
    /// Bellek bu aralıkla ölçülür (ölçüm ucuz ama her karede gereksiz).
    public static let checkMs = 1_000
    /// Önbellek boşaltma ve günlük satırı en çok bu aralıkla (uyarılar art arda gelir).
    public static let flushMs = 10_000

    private var sparseUntil: Int?
    private var checkedAt: Int?
    private var flushedAt: Int?
    private var frames = 0

    public init() {}

    /// Ayak izi sınırın `share` payını geçti mi. `availableMB` nil (sınır bilinmiyor) ise hayır.
    public static func overLimit(footprintMB: Int, availableMB: Int?) -> Bool {
        guard let availableMB, footprintMB > 0, availableMB >= 0 else { return false }
        return Double(footprintMB) >= share * Double(footprintMB + availableMB)
    }

    /// Günlük satırı: "bellek koruması: 1250 MB, önbellek boşaltıldı".
    public static func line(memoryMB: Int) -> String { "bellek koruması: \(memoryMB) MB, önbellek boşaltıldı" }

    /// Seyrek mi (uyarı ya da eşik aşımından beri `sparseMs` geçmedi).
    public func sparse(now: Int) -> Bool {
        guard let sparseUntil else { return false }
        return now < sparseUntil && sparseUntil - now <= Self.sparseMs
    }

    /// Telefon aramasının aralık katsayısı (1 olağan).
    public func phoneFactor(now: Int) -> Int { sparse(now: now) ? Self.phoneSlowdown : 1 }

    /// Sistem bellek uyarısı gönderdi: seyrekleşir. Önbellek boşaltılmalıysa true (en çok `flushMs`'de bir).
    public mutating func warned(now: Int) -> Bool {
        sparseUntil = now + Self.sparseMs
        return takeFlush(now: now)
    }

    /// Kare geldi: `checkMs`'de bir bellek ölçülür (`measure`: ayak izi ve sistemin verebileceği, MB). Eşik aşıldıysa
    /// seyrekleşir. Dönen `flush`: önbellek boşaltılmalı (ölçülen bellekle); `takes`: bu kare işlensin mi.
    public mutating func frame(now: Int, measure: () -> (footprintMB: Int, availableMB: Int?)) -> (takes: Bool, flush: Int?) {
        var flush: Int?
        if checkedAt.map({ now < $0 || now - $0 >= Self.checkMs }) ?? true {
            checkedAt = now
            let memory = measure()
            if Self.overLimit(footprintMB: memory.footprintMB, availableMB: memory.availableMB) {
                sparseUntil = now + Self.sparseMs
                if takeFlush(now: now) { flush = memory.footprintMB }
            }
        }
        guard sparse(now: now) else {
            frames = 0
            return (true, flush)
        }
        frames += 1
        return (frames % Self.frameStride == 1 || Self.frameStride <= 1, flush)
    }

    private mutating func takeFlush(now: Int) -> Bool {
        if let flushedAt, now >= flushedAt, now - flushedAt < Self.flushMs { return false }
        flushedAt = now
        return true
    }

    public mutating func reset() {
        sparseUntil = nil
        checkedAt = nil
        flushedAt = nil
        frames = 0
    }
}
