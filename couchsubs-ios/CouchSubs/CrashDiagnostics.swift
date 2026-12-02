// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import Foundation
import MetricKit

/// iPhone'un çökme özetleri ("Günlüğü gönder"in "=== çökme özetleri ===" bölümü; Windows'ta %LOCALAPPDATA%\CouchSubs\cokme,
/// Mac'te DiagnosticReports, Android'de ApplicationExitInfo karşılığı). İki kaynak, Library/Logs/CouchSubs/cokme altına
/// metin olarak yazılır (en çok 10 dosya; CrashSummaries.save):
/// - MetricKit tanıları: iOS çökmeyi (sinyal, istisna, sonlandırma nedeni, yığın), takılmayı ve işlemci aşımını bir sonraki
///   açılışta verir. Günlük ölçümlerde ön/arka planda bellek sınırı (jetsam), izleyici (watchdog) gibi olağan dışı kapanış
///   sayısı varsa o da yazılır.
/// - Önceki çeviri oturumunun durdurulmadan bitmesi (SessionHealth izi; son bellek/ısı satırıyla).
/// Dosyalar telefonda kalır; yalnız kullanıcı "Günlüğü gönder"e ya da "Günlükleri paylaş"a basınca maskelenmiş özet gider.
final class CrashDiagnostics: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashDiagnostics()

    static var folder: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/CouchSubs/cokme", isDirectory: true)
    }

    private var started = false

    /// Açılışta bir kez: MetricKit bekleyen tanıları bu çağrıdan sonra verir.
    func start() {
        guard !started else { return }
        started = true
        MXMetricManager.shared.add(self)
    }

    /// Son 7 günün özetleri (gönderilecek bölüm için).
    static func summaries(now: Date = Date()) -> [CrashSummary] {
        CrashSummaries.load(from: folder, now: now)
    }

    /// Önceki oturum durdurulmadan bitti (SessionHealth.unexpectedEnd).
    static func recordUnexpectedEnd(_ message: String, date: Date = Date()) {
        CrashSummaries.save("Tür: çeviri oturumu durdurulmadan bitti (iOS kapattı ya da uygulama çöktü)\n\(message)\n",
                            kind: "oturum", date: date, in: folder)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for (kind, text) in Self.describe(payload) {
                CrashSummaries.save(text, kind: kind, date: payload.timeStampEnd, in: Self.folder)
            }
        }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            guard let exits = payload.applicationExitMetrics, Self.abnormalExits(exits) > 0 else { continue }
            let text = "Tür: olağan dışı kapanış sayıları (MetricKit günlük ölçümü)\n" +
                "Aralık: \(payload.timeStampBegin) – \(payload.timeStampEnd)\n" +
                "Sürüm: \(payload.latestApplicationVersion)\n" +
                String(decoding: exits.jsonRepresentation(), as: UTF8.self) + "\n"
            CrashSummaries.save(text, kind: "kapanislar", date: payload.timeStampEnd, in: Self.folder)
        }
    }

    /// Ön ve arka planda olağan olmayan kapanışların toplamı (bellek sınırı, bozuk bellek erişimi, izleyici, …).
    static func abnormalExits(_ exits: MXAppExitMetric) -> Int {
        let foreground = exits.foregroundExitData, background = exits.backgroundExitData
        return foreground.cumulativeMemoryResourceLimitExitCount + foreground.cumulativeBadAccessExitCount
            + foreground.cumulativeAbnormalExitCount + foreground.cumulativeIllegalInstructionExitCount
            + foreground.cumulativeAppWatchdogExitCount
            + background.cumulativeMemoryResourceLimitExitCount + background.cumulativeBadAccessExitCount
            + background.cumulativeAbnormalExitCount + background.cumulativeIllegalInstructionExitCount
            + background.cumulativeAppWatchdogExitCount + background.cumulativeCPUResourceLimitExitCount
    }

    /// Her tanı bir özet: başta okunur satırlar (tür, sürüm, istisna, sinyal, sonlandırma nedeni), sonra MetricKit'in JSON'u
    /// (yığın ağacı dahil).
    static func describe(_ payload: MXDiagnosticPayload) -> [(kind: String, text: String)] {
        var result: [(String, String)] = []
        let range = "Aralık: \(payload.timeStampBegin) – \(payload.timeStampEnd)\n"
        func meta(_ diagnostic: MXDiagnostic) -> String {
            let data = diagnostic.metaData
            return "Sürüm: \(diagnostic.applicationVersion) (\(data.applicationBuildVersion)), \(data.osVersion), \(data.deviceType)\n"
        }
        func json(_ diagnostic: MXDiagnostic) -> String { String(decoding: diagnostic.jsonRepresentation(), as: UTF8.self) + "\n" }
        for crash in payload.crashDiagnostics ?? [] {
            var text = "Tür: çökme (MetricKit)\n" + range + meta(crash)
            if let type = crash.exceptionType { text += "İstisna türü: \(type)\n" }
            if let code = crash.exceptionCode { text += "İstisna kodu: \(code)\n" }
            if let signal = crash.signal { text += "Sinyal: \(signal)\n" }
            if let reason = crash.terminationReason { text += "Sonlandırma nedeni: \(reason)\n" }
            if let region = crash.virtualMemoryRegionInfo { text += "Bellek bölgesi: \(region)\n" }
            if #available(iOS 17.0, *), let objc = crash.exceptionReason {
                text += "Objective-C istisnası: \(objc.exceptionName): \(objc.composedMessage)\n"
            }
            result.append(("cokme", text + json(crash)))
        }
        for hang in payload.hangDiagnostics ?? [] {
            result.append(("takilma", "Tür: takılma (MetricKit), süre \(hang.hangDuration)\n" + range + meta(hang) + json(hang)))
        }
        for cpu in payload.cpuExceptionDiagnostics ?? [] {
            result.append(("islemci", "Tür: işlemci aşımı (MetricKit), \(cpu.totalCPUTime) / \(cpu.totalSampledTime)\n"
                + range + meta(cpu) + json(cpu)))
        }
        return result
    }
}
