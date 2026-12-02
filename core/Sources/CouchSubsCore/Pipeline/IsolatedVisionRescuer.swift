// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import Foundation
import Vision

/// iPhone ve iPad'in yedek okuyucusu (#1503): ayrı süreç açılamayan cihazda, asıl okuyucu kilitli kalınca
/// (`ReadQueue.isPrimaryParked`) okumayı sürdürmeye çalışan bağımsız yol.
///
/// Kullanıcı günlüklerinde (iPhone 1.0.13–1.0.14, #1490, #1494, #1503) takılan Vision isteği iptal edilse de hiç dönmedi;
/// yeniden kurulan okuyucu da tek okuma bitiremeden takıldı ve okumalar uygulama kapatılana dek `stuck` ile döndü
/// ("çeviri 10 dakikada bir duruyor, kapatıp açınca düzeliyor", "Ekran çevrilemedi"). Durdur / Başlat düzeltmiyordu:
/// kilit süreçteydi. Mac'te aynı durumda okumalar ayrı süreçteki yardımcıya geçer; iPhone'da yardımcı süreç yoktur.
///
/// Bu yedek, asıl okuyucunun paylaştığı her şeyden ayrılır: kare işlemci belleğine kopyalanır (görüntü çözücünün
/// yüzeyine bağlı kalmaz), istek kendi Vision oturumunda (`VNSequenceRequestHandler`) ve yalnız işlemcide çalışır.
/// Kilidin bunlardan birinde olup olmadığı cihazda kesinleşmedi: yedek de takılırsa `ReadQueue` onu bırakıp
/// (`abandon`, yeni oturum) yeniden dener, art arda `maxRescueFailures` kez olursa bırakır; durum eskisinden kötü olmaz.
/// Yedek yalnız asıl okuyucu kilitliyken kullanılır (`ReadQueue.rescuesOnlyWhenParked`): olağan okumada aynı anda
/// ikinci Vision isteği verilmez (#385).
public final class IsolatedVisionRescuer: ReadRescuer, @unchecked Sendable {
    private let lock = NSLock()
    private var handler = VNSequenceRequestHandler()
    private var fast = false
    private var readCount = 0
    /// Her kilitlenmede ilk başarılı okumada bir kez çağrılır (günlük: yedek okuyabildi mi).
    private let onFirstRead: (@Sendable (_ ms: Int, _ fast: Bool) -> Void)?

    /// İsabetli düzeyde okuma bundan uzun sürerse yedek hızlı düzeye geçer (işlemcide isabetli düzey ısınan telefonda
    /// yavaştır; okuma `ReadQueue.defaultTimeoutMs`'i aşarsa yedek takılmış sayılırdı).
    static let slowAccurateMs = 2_500

    public init(onFirstRead: (@Sendable (_ ms: Int, _ fast: Bool) -> Void)? = nil) {
        self.onFirstRead = onFirstRead
    }

    public func recognize(_ image: CGImage, language: String) throws -> Reading {
        let (handler, fast) = lock.withLock { (self.handler, self.fast) }
        let started = ReadQueue.uptimeMs()
        let reading = try VisionReader.recognizeIsolated(image, language: language, fast: fast, handler: handler)
        let ms = ReadQueue.uptimeMs() - started
        let first: Bool = lock.withLock {
            if !fast, ms > Self.slowAccurateMs { self.fast = true }
            readCount += 1
            return readCount == 1
        }
        if first { onFirstRead?(ms, fast) }
        return reading
    }

    /// Yedekteki okuma da dönmedi: sonraki okuma yeni bir Vision oturumunda yapılır. Takılan iş parçacığı durdurulamaz.
    public func abandon() {
        lock.withLock { handler = VNSequenceRequestHandler() }
    }

    /// Asıl okuyucu düzeldi: sonraki kilitlenmede yedek yeniden isabetli düzeyde başlar.
    public func standDown() {
        lock.withLock {
            fast = false
            readCount = 0
        }
    }

    public var isFullQuality: Bool { lock.withLock { !fast } }
}
