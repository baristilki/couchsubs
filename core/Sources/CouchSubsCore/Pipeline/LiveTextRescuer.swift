// SPDX-License-Identifier: AGPL-3.0-only

#if canImport(VisionKit)
import CoreGraphics
import Foundation
import VisionKit

/// Sistemin Canlı Metin hizmetiyle (VisionKit `ImageAnalyzer`) okuyan yedek (#1667). iPhone'da süreç genelinde kilitlenen
/// Vision'dan uygulamayı kapatmadan çıkmanın yolu.
///
/// #1667 (iPhone 16 Pro, 1.0.17 ve 1.0.20): takılan Vision isteği iptal edilse de dönmedi; yeniden kurulan okuyucu da
/// #1571'in yedeği (`IsolatedVisionRescuer`: ayrı Vision oturumu, yalnız işlemci) de üst üste takıldı, okuma uygulama
/// kapatılana dek (20 dk) durdu. Bu süreçteki her Vision isteği aynı kilidi bekler: Mac'te bir isabetli istek 35 sn
/// sürerken ayrı oturumdaki yalnız-işlemci isteği de 35 sn bekledi, ancak o bitince döndü. Yedek bu yüzden süreç
/// içinde kalamaz; iPhone'da ayrı süreç açılamaz (Mac'te `OcrHelperRescuer` ayrı süreçtir).
///
/// `ImageAnalyzer` yazıyı sistemin medya çözümleme hizmetinde (`mediaanalysisd`, VisionKitCore `VKImageAnalyzerMadInterface`
/// ile XPC) tanır: uygulamanın Vision kilidine bağlı değildir. Satırların yerini vermez (yalnız metin), bu yüzden tam
/// kalite sayılmaz (`isFullQuality` false): asıl okuyucu düzelince ona dönülür.
///
/// Takılan çağrı iş parçacığı biriktirmez: sonuç `waitMs` içinde gelmezse istek iptal edilir, iş parçacığı serbest kalır.
@available(iOS 16.0, macOS 13.0, *)
public final class LiveTextRescuer: ReadRescuer, @unchecked Sendable {
    private let lock = NSLock()
    private var analyzer = ImageAnalyzer()
    private var readCount = 0
    private let waitMs: Int
    private let onFirstRead: (@Sendable (_ ms: Int) -> Void)?

    /// Cihaz Canlı Metin'i destekliyor mu (A12 ve sonrası).
    public static var isSupported: Bool { ImageAnalyzer.isSupported }

    /// `waitMs`: sonuç bu kadar gelmezse istek iptal edilir; `ReadQueue`'nun sınırından biraz uzun olmalı ki okuma önce
    /// orada takılı sayılsın.
    public init(waitMs: Int = ReadQueue.defaultTimeoutMs + 2_000, onFirstRead: (@Sendable (_ ms: Int) -> Void)? = nil) {
        self.waitMs = waitMs
        self.onFirstRead = onFirstRead
    }

    public func recognize(_ image: CGImage, language: String) throws -> Reading {
        let analyzer = lock.withLock { self.analyzer }
        let locales = Self.locales(for: language)
        // Kare işlemci belleğine kopyalanır: hizmete gönderilen görüntü çözücünün yüzeyine bağlı kalmaz.
        let copy = VisionReader.cpuCopy(of: image) ?? image
        let started = ReadQueue.uptimeMs()
        let outcome = Outcome()
        let task = Task.detached(priority: .userInitiated) {
            do {
                var configuration = ImageAnalyzer.Configuration([.text])
                configuration.locales = locales
                let analysis = try await analyzer.analyze(copy, orientation: .up, configuration: configuration)
                outcome.finish(.success(analysis.transcript))
            } catch {
                outcome.finish(.failure(error))
            }
        }
        let wait = { () throws -> String in
            guard let result = outcome.wait(ms: self.waitMs) else {
                task.cancel()
                throw ReadQueueError.timedOut(ms: self.waitMs)
            }
            return try result.get()
        }
        let text: String
        if let cancellation = ReadQueue.currentCancellation {
            text = try cancellation.run(onCancel: { task.cancel(); outcome.finish(.failure(CancellationError())) }, wait)
        } else {
            text = try wait()
        }
        let ms = ReadQueue.uptimeMs() - started
        let first: Bool = lock.withLock {
            readCount += 1
            return readCount == 1
        }
        if first { onFirstRead?(ms) }
        return Reading(text: text)
    }

    /// Hizmetteki okuma da dönmedi: sonraki okuma yeni bir çözümleyiciyle yapılır.
    public func abandon() {
        lock.withLock {
            analyzer = ImageAnalyzer()
            readCount = 0
        }
    }

    public func standDown() {
        lock.withLock { readCount = 0 }
    }

    /// Satırların yeri bilinmez; asıl okuyucunun düzeyinde sayılmaz.
    public var isFullQuality: Bool { false }

    /// "en" → "en-US": Canlı Metin bölgeli dil adı ister; desteklenmiyorsa boş (sistem kendisi seçer).
    static func locales(for language: String, supported: [String] = ImageAnalyzer.supportedTextRecognitionLanguages) -> [String] {
        if supported.contains(language) { return [language] }
        let base = language.split(separator: "-").first.map(String.init) ?? language
        if let match = supported.first(where: { $0 == "\(base)-US" }) ?? supported.first(where: { $0.hasPrefix("\(base)-") }) {
            return [match]
        }
        return []
    }

    /// Bir kez teslim edilen sonuç; çağıran sınırlı süre bekler.
    private final class Outcome: @unchecked Sendable {
        private let lock = NSLock()
        private let semaphore = DispatchSemaphore(value: 0)
        private var result: Result<String, Error>?
        func finish(_ value: Result<String, Error>) {
            let first: Bool = lock.withLock {
                guard result == nil else { return false }
                result = value
                return true
            }
            if first { semaphore.signal() }
        }
        func wait(ms: Int) -> Result<String, Error>? {
            guard semaphore.wait(timeout: .now() + .milliseconds(ms)) == .success else { return nil }
            return lock.withLock { result }
        }
    }
}
#endif

/// Sırayla denenen yedekler (#1667): biri art arda `switchAfter` kez takılırsa sıradakine geçilir (sona gelince başa).
/// iPhone: önce Canlı Metin hizmeti (süreç dışı), o da olmazsa ayrı Vision oturumu. Mac: önce ayrı süreçteki yardımcı,
/// o da art arda takılırsa Canlı Metin hizmeti.
public final class ChainedRescuer: ReadRescuer, @unchecked Sendable {
    private let lock = NSLock()
    private let rescuers: [ReadRescuer]
    private let switchAfter: Int
    private var index = 0
    private var failures = 0
    /// Sıradaki yedeğe geçildi (günlük): yeni yedeğin sırası (0'dan) ve adı.
    public var onSwitch: (@Sendable (_ index: Int, _ name: String) -> Void)?
    private let names: [String]

    public init(_ rescuers: [(name: String, rescuer: ReadRescuer)], switchAfter: Int = 2) {
        precondition(!rescuers.isEmpty)
        self.rescuers = rescuers.map(\.rescuer)
        self.names = rescuers.map(\.name)
        self.switchAfter = max(1, switchAfter)
    }

    private var current: ReadRescuer { lock.withLock { rescuers[index] } }

    /// Şu an kullanılan yedeğin adı.
    public var currentName: String { lock.withLock { names[index] } }

    public func recognize(_ image: CGImage, language: String) throws -> Reading {
        let reading = try current.recognize(image, language: language)
        lock.withLock { failures = 0 }
        return reading
    }

    public func abandon() {
        let (abandoned, switched): (ReadRescuer, (Int, String)?) = lock.withLock {
            let abandoned = rescuers[index]
            failures += 1
            guard failures >= switchAfter, rescuers.count > 1 else { return (abandoned, nil) }
            failures = 0
            index = (index + 1) % rescuers.count
            return (abandoned, (index, names[index]))
        }
        abandoned.abandon()
        if let switched { onSwitch?(switched.0, switched.1) }
    }

    /// Asıl okuyucu düzeldi: sonraki kilitlenmede ilk yedekten başlanır.
    public func standDown() {
        lock.withLock {
            index = 0
            failures = 0
        }
        rescuers.forEach { $0.standDown() }
    }

    public var isFullQuality: Bool { current.isFullQuality }

    public func preferFullQuality() { rescuers.forEach { $0.preferFullQuality() } }
}
