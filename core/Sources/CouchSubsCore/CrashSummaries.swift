// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Bir çökme ya da beklenmedik kapanış özeti (yalnız metin; döküm değil).
public struct CrashSummary: Equatable, Sendable {
    public var name: String
    public var date: Date
    public var text: String

    public init(name: String, date: Date, text: String) {
        self.name = name
        self.date = date
        self.text = text
    }
}

/// "Günlüğü gönder" paketinin "=== çökme özetleri ===" bölümü. Kaynaklar platforma göre: Windows'ta
/// %LOCALAPPDATA%\CouchSubs\cokme\*.txt (yerel çökme işleyicisinin özetleri; .dmp dökümleri hariç), Mac'te macOS'un
/// ~/Library/Logs/DiagnosticReports/CouchSubs-*.ips raporları, iPhone'da MetricKit tanıları ve durdurulmadan biten
/// oturumun izi (Library/Logs/CouchSubs/cokme), Android'de ApplicationExitInfo (Android 11+) ve yakalanmamış Java hatası.
/// Son 7 günün en yeni 5 özeti, her biri en çok 64 KB (büyükse başı ve sonu kalır), günlüklerle aynı maskelemeyle
/// (LogShare.redact) eklenir. Windows CrashSummaries.cs ve Android CrashSummaries.kt ile aynı biçim; üçü de ortak deneme
/// dosyası crash-section.json ile sınanır.
public enum CrashSummaries {
    public static let header = "=== çökme özetleri ==="
    public static let maxAge: TimeInterval = 7 * 24 * 3600
    public static let maxCount = 5
    public static let maxBytes = 64 * 1024
    /// Uygulamanın kendi yazdığı özet klasöründe en çok bu kadar dosya tutulur.
    public static let keepFiles = 10

    /// Bölümün metni: başlık, sonra her özet "--- ad (yyyy-MM-dd HH:mm) ---" satırıyla, en yenisi başta.
    public static func section(_ summaries: [CrashSummary], now: Date, maxCount: Int = CrashSummaries.maxCount,
                               maxBytes: Int = CrashSummaries.maxBytes) -> String {
        let chosen = summaries
            .filter { now.timeIntervalSince($0.date) <= maxAge }
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.name > $1.name }
            .prefix(maxCount)
        guard !chosen.isEmpty else { return header + "\n\n(son 7 günde çökme özeti yok)" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        var parts = [header]
        for summary in chosen {
            var body = summary.text.replacingOccurrences(of: "\r\n", with: "\n")
            while body.hasSuffix("\n") { body.removeLast() }
            body = body.isEmpty ? "(boş)" : clip(LogShare.redact(body), maxBytes: maxBytes)
            parts.append("--- \(summary.name) (\(formatter.string(from: summary.date))) ---\n\(body)")
        }
        return parts.joined(separator: "\n\n")
    }

    /// `maxBytes`'ı (UTF-8) aşan metnin baştan 5/8'i ve sondan 1/4'ü kadar bütün satırı kalır; arası tek satırla
    /// belirtilir. Özetin başında hata kodu ve yığın, sonunda son günlük satırları ve sistemin kaydı durur.
    public static func clip(_ text: String, maxBytes: Int) -> String {
        guard text.utf8.count > maxBytes else { return text }
        let lines = text.components(separatedBy: "\n")
        let headBudget = maxBytes * 5 / 8, tailBudget = maxBytes / 4
        var head = 0, used = 0
        while head < lines.count, used + lines[head].utf8.count + 1 <= headBudget {
            used += lines[head].utf8.count + 1
            head += 1
        }
        var last = lines.count - 1
        used = 0
        while last >= head, used + lines[last].utf8.count + 1 <= tailBudget {
            used += lines[last].utf8.count + 1
            last -= 1
        }
        return (Array(lines[..<head]) + ["… (\(last + 1 - head) satır atlandı) …"] + Array(lines[(last + 1)...])).joined(separator: "\n")
    }

    // MARK: - Önceki oturum beklenmedik bitti

    /// Satırın en uzun hâli (karakter).
    public static let lastLineLength = 200

    private static func timeFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }

    /// Önceki oturum (Mac: uygulamanın çalışması; iPhone/Android: çeviri oturumu; Windows: uygulamanın çalışması) olağan
    /// biçimde kapanmadıysa açılışta günlüğe yazılan satır. Dört platformda aynı biçim (unexpected-end.json):
    /// "önceki oturum beklenmedik bitti: başlangıç 2026-11-30 11:42:01, süre 6 sn, son satır: [2026-11-30 11:42:07] …".
    public static func unexpectedEndLine(started: Date, lastAt: Date?, lastLine: String?) -> String {
        let head = "önceki oturum beklenmedik bitti: başlangıç \(timeFormatter().string(from: started))"
        guard let lastAt, let lastLine else { return head + ", süre bilinmiyor, son satır yok" }
        let line = lastLine.count > lastLineLength ? String(lastLine.prefix(lastLineLength - 1)) + "…" : lastLine
        if lastAt < started { return head + ", süre bilinmiyor, son satır (oturumdan önce): \(line)" }
        let seconds = Int(lastAt.timeIntervalSince(started))
        let duration = seconds < 120 ? "\(seconds) sn" : "\(seconds / 60) dk \(seconds % 60) sn"
        return head + ", süre \(duration), son satır: \(line)"
    }

    /// Günlükte `before` anına kadarki son zamanlı satır ("[yyyy-AA-gg SS:dd:ss…" ile başlayan; salise sayılmaz, eşit
    /// zamanda sonraki satır). Yoksa nil.
    public static func lastLogLine(_ lines: [String], before: Date) -> (at: Date, line: String)? {
        let formatter = timeFormatter()
        var found: (at: Date, line: String)?
        for raw in lines {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            guard line.count >= 20, line.first == "[",
                  let time = formatter.date(from: String(line.dropFirst().prefix(19))) else { continue }
            if time <= before, found.map({ time >= $0.at }) ?? true { found = (time, line) }
        }
        return found
    }

    /// Günlük dosyalarının (son 64 KB'ları) içinde `before` anına kadarki en yeni satır.
    public static func lastLogLine(in files: [URL], before: Date) -> (at: Date, line: String)? {
        var best: (at: Date, line: String)?
        for file in files {
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.seek(toOffset: size > 65_536 ? size - 65_536 : 0)
            guard let data = try? handle.readToEnd() else { continue }
            let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
            if let found = lastLogLine(lines, before: before), best.map({ found.at > $0.at }) ?? true { best = found }
        }
        return best
    }

    /// Uygulamanın çalışma işareti (Mac): açılışta konur, olağan kapanışta silinir. Açılışta işaret duruyorsa önceki
    /// çalışma beklenmedik bitmiştir; dönen satır günlüğe yazılır (son satır `logs` içinden, bu açılıştan önceki).
    public enum RunMarker {
        public static let key = "crashSummaries.runStartedAt"

        public static func begin(defaults: UserDefaults = .standard, logs: [URL], now: Date = Date()) -> String? {
            let previous = defaults.object(forKey: key) as? Date
            defaults.set(now, forKey: key)
            guard let previous else { return nil }
            let last = lastLogLine(in: logs, before: now)
            return unexpectedEndLine(started: previous, lastAt: last?.at, lastLine: last?.line)
        }

        public static func end(defaults: UserDefaults = .standard) {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Dosyalar

    /// Klasördeki özetler (adı `matching`'e uyan dosyalar; tarih dosyanın değişme anı). Okunamayan atlanır. Yalnız son
    /// 7 günün dosyaları okunur; büyük dosyanın en çok ilk 1 MB'ı.
    public static func load(from folder: URL, now: Date = Date(), matching: (String) -> Bool = { $0.hasSuffix(".txt") },
                            fileManager: FileManager = .default) -> [CrashSummary] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let files = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                         options: [.skipsHiddenFiles])) ?? []
        return files.compactMap { file in
            guard matching(file.lastPathComponent),
                  let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  let date = values.contentModificationDate, now.timeIntervalSince(date) <= maxAge,
                  let handle = try? FileHandle(forReadingFrom: file) else { return nil }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 1 << 20) else { return nil }
            return CrashSummary(name: file.lastPathComponent, date: date, text: String(decoding: data, as: UTF8.self))
        }
    }

    /// Uygulamanın kendi özetini yazar ("20261130-141500-tur.txt") ve klasörde en yeni `keepFiles` dosyayı bırakır.
    @discardableResult
    public static func save(_ text: String, kind: String, date: Date = Date(), in folder: URL) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("\(formatter.string(from: date))-\(kind).txt")
            try Data(text.utf8).write(to: file, options: .atomic)
            prune(folder)
            return file
        } catch {
            return nil
        }
    }

    /// Klasörde en yeni `keep` özet kalır (adlar zamanla başladığı için ada göre).
    public static func prune(_ folder: URL, keep: Int = keepFiles) {
        let manager = FileManager.default
        let files = ((try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "txt" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for file in files.dropFirst(keep) { try? manager.removeItem(at: file) }
    }
}
