// SPDX-License-Identifier: AGPL-3.0-only
#if canImport(CoreGraphics)
import CoreGraphics
import CoreText
import XCTest
@testable import CouchSubsCore

/// Süreç genelindeki Vision kilidi (#1667): kilit tutulurken bu süreçteki her Vision isteği (asıl okuyucu, yeniden kurulan
/// okuyucu, ayrı Vision oturumundaki yedek) bekler. İptal edilen bekleyen istek döner; kilidi tutan istek iptalle de dönmez.
private final class ProcessVisionLock: @unchecked Sendable {
    private let condition = NSCondition()
    private var held = true
    private var cancelled = 0
    private var holderTaken = false
    /// İlk istek kilidi tutar ve iptalle de dönmez (kullanıcı günlüğü: "istek iptal edildi", 20 dk dönmedi). Sonrakiler
    /// kilidi bekler; okuma kuyruğunun iptali gelirse `CancellationError` ile döner (iş parçacığı serbest kalır).
    func pass() throws {
        let cancellation = ReadQueue.currentCancellation
        let holder: Bool = { condition.lock(); defer { condition.unlock() }; let first = !holderTaken; holderTaken = true; return first }()
        var gaveUp = false
        let wait = { [self] in
            condition.lock()
            while held && !gaveUp { condition.wait() }
            condition.unlock()
        }
        if let cancellation {
            try cancellation.run(onCancel: { [self] in
                condition.lock()
                if !holder { gaveUp = true }
                cancelled += 1
                condition.broadcast()
                condition.unlock()
            }, wait)
        } else {
            wait()
        }
        condition.lock()
        defer { condition.unlock() }
        if gaveUp && held { throw CancellationError() }
    }
    var cancelCount: Int { condition.lock(); defer { condition.unlock() }; return cancelled }
    func free() {
        condition.lock()
        held = false
        condition.broadcast()
        condition.unlock()
    }
}

/// Bu süreçte Vision ile okuyan yedeğin yerine (`IsolatedVisionRescuer`): o da süreç kilidini bekler.
private final class InProcessRescuer: ReadRescuer, @unchecked Sendable {
    let vision: ProcessVisionLock
    private let lock = NSLock()
    private var abandons = 0
    init(_ vision: ProcessVisionLock) { self.vision = vision }
    func recognize(_ image: CGImage, language: String) throws -> Reading {
        try vision.pass()
        return Reading(text: "ayrı oturum")
    }
    func abandon() { lock.withLock { abandons += 1 } }
    func standDown() {}
    var abandonCount: Int { lock.withLock { abandons } }
}

/// Süreç dışında okuyan yedeğin yerine (`LiveTextRescuer`, Mac'te `OcrHelperRescuer`): kilitten etkilenmez. `failFirst`
/// kadar okuması takılır (hizmet geçici olarak yanıt vermiyor), iptal gelince döner.
private final class OutOfProcessRescuer: ReadRescuer, @unchecked Sendable {
    private let lock = NSLock()
    private var failuresLeft: Int
    private var reads = 0
    init(failFirst: Int = 0) { failuresLeft = failFirst }
    func recognize(_ image: CGImage, language: String) throws -> Reading {
        let hang: Bool = lock.withLock {
            guard failuresLeft > 0 else { reads += 1; return false }
            failuresLeft -= 1
            return true
        }
        if hang {
            let semaphore = DispatchSemaphore(value: 0)
            guard let cancellation = ReadQueue.currentCancellation else { throw ReadQueueError.stuck }
            try cancellation.run(onCancel: { semaphore.signal() }) { semaphore.wait() }
            throw CancellationError()
        }
        return Reading(text: "süreç dışı")
    }
    func abandon() {}
    func standDown() {}
    var isFullQuality: Bool { false }
    var readCount: Int { lock.withLock { reads } }
}

private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [ReadQueue.Event] = []
    func add(_ event: ReadQueue.Event) { lock.withLock { list.append(event) } }
    var all: [ReadQueue.Event] { lock.withLock { list } }
}

final class VisionLockRescueTests: XCTestCase {
    private static func readThroughRescuer(_ vision: ProcessVisionLock) throws -> String {
        guard let rescuer = ReadQueue.activeRescuer else {
            try vision.pass()
            return "asıl"
        }
        let image = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        return try rescuer.recognize(image, language: "en").text
    }

    private static func park(_ queue: ReadQueue, _ vision: ProcessVisionLock, _ events: EventLog) async throws {
        _ = try? await queue.run { try Self.readThroughRescuer(vision) }
        for _ in 0..<300 where !events.all.contains(where: { if case .abandoned = $0 { true } else { false } }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try? await queue.run { try Self.readThroughRescuer(vision) }
    }

    /// #1667 (iPhone 16 Pro, 1.0.20, 00:53 ve 23:44): asıl okuyucu kilitlendi, ayrı Vision oturumundaki yedek de üç kez
    /// takıldı, okuma uygulama kapatılana dek durdu. Artık yedekler sırayla denenir: süreç içindeki yedek art arda takılınca
    /// süreç dışındaki yedeğe geçilir, altyazı uygulama kapatılmadan sürer. Takılan yedek istekleri iptal edilir (iş
    /// parçacığı birikmez).
    func testParkedReaderEscapesProcessWideLockThroughOutOfProcessRescuer() async throws {
        defer { VisionReader.useFastLevel = false }
        let vision = ProcessVisionLock()
        defer { vision.free() }
        let queue = ReadQueue(label: "test.1667.chain", timeoutMs: 60, abandonStallAfterMs: 120, abandonRetryMs: 30,
                              cancelsAbandonedRead: { true })
        let inProcess = InProcessRescuer(vision)
        let outOfProcess = OutOfProcessRescuer()
        // #1667'deki gibi süreç içi yedek önde: art arda takılınca süreç dışına geçilmeli. (Uygulamada süreç dışı yedek
        // öndedir; bu sıra en kötü durumu sınar.)
        let reversed = ChainedRescuer([(name: "ayrı oturum", rescuer: inProcess), (name: "süreç dışı", rescuer: outOfProcess)])
        queue.rescuer = reversed
        queue.rescuesOnlyWhenParked = true
        let events = EventLog()
        queue.onEvent = { events.add($0) }

        try await Self.park(queue, vision, events)
        XCTAssertTrue(queue.isPrimaryParked)

        // Süreç içi yedek iki kez takılır (kilit), sonra süreç dışı yedeğe geçilir.
        for _ in 0..<2 { _ = try? await queue.run { try Self.readThroughRescuer(vision) } }
        XCTAssertEqual(inProcess.abandonCount, 2)
        XCTAssertEqual(reversed.currentName, "süreç dışı")
        let text = try await queue.run { try Self.readThroughRescuer(vision) }
        XCTAssertEqual(text, "süreç dışı", "kilit sürerken altyazı süreç dışı yedekten okunmalı")
        XCTAssertTrue(queue.isPrimaryParked)
        XCTAssertTrue(queue.showsRescueNotice, "satır yeri olmayan yedekte not gösterilir")

        // Takılan yedek istekleri iptal edildi: bekleyen iş parçacıkları döndü.
        for _ in 0..<100 where vision.cancelCount < 3 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertGreaterThanOrEqual(vision.cancelCount, 3, "bırakılan asıl okuma + iki takılan yedek okuma iptal edilmeli")
    }

    /// Yedekler de art arda takılınca eskiden okuma uygulama kapatılana dek duruyordu (#1667: 20 dk). Artık yedek
    /// `rescueRetryMs` sonra yeniden denenir; hizmet o arada düzeldiyse altyazı kendiliğinden geri gelir.
    func testRescueThatGaveUpIsRetriedLater() async throws {
        defer { VisionReader.useFastLevel = false }
        let vision = ProcessVisionLock()
        defer { vision.free() }
        let queue = ReadQueue(label: "test.1667.retry", timeoutMs: 60, maxRescueFailures: 2, abandonStallAfterMs: 120,
                              abandonRetryMs: 30, rescueRetryMs: 300, cancelsAbandonedRead: { true })
        let rescuer = OutOfProcessRescuer(failFirst: 2)
        queue.rescuer = rescuer
        queue.rescuesOnlyWhenParked = true
        let events = EventLog()
        queue.onEvent = { events.add($0) }

        try await Self.park(queue, vision, events)
        XCTAssertTrue(queue.isPrimaryParked)
        for _ in 0..<2 { _ = try? await queue.run { try Self.readThroughRescuer(vision) } }
        XCTAssertEqual(events.all.filter { if case .rescueFailed = $0 { true } else { false } }.count, 2)

        // Sınır doldu: hemen yeni okuma verilmez.
        do {
            _ = try await queue.run { try Self.readThroughRescuer(vision) }
            XCTFail("sınır dolunca okuma hemen verilmemeliydi")
        } catch {
            XCTAssertEqual(error as? ReadQueueError, .stuck)
        }

        // Bekleme dolunca yedek yeniden denenir ve okur.
        try await Task.sleep(for: .milliseconds(350))
        let text = try await queue.run { try Self.readThroughRescuer(vision) }
        XCTAssertEqual(text, "süreç dışı")
        XCTAssertEqual(rescuer.readCount, 1)
        // Başarılı okuma sayacı sıfırlar: sonraki okumalar da beklemeden yedekte.
        let again = try await queue.run { try Self.readThroughRescuer(vision) }
        XCTAssertEqual(again, "süreç dışı")
    }

    func testChainSwitchesAfterRepeatedFailuresAndResetsOnStandDown() throws {
        let first = OutOfProcessRescuer(), second = OutOfProcessRescuer()
        let chain = ChainedRescuer([(name: "bir", rescuer: first), (name: "iki", rescuer: second)], switchAfter: 2)
        var switched: [String] = []
        let lock = NSLock()
        chain.onSwitch = { _, name in lock.withLock { switched.append(name) } }
        chain.abandon()
        XCTAssertEqual(chain.currentName, "bir")
        chain.abandon()
        XCTAssertEqual(chain.currentName, "iki")
        chain.abandon()
        chain.abandon()
        XCTAssertEqual(chain.currentName, "bir", "sona gelince başa dönülür")
        XCTAssertEqual(lock.withLock { switched }, ["iki", "bir"])
        chain.abandon()
        let image = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        _ = try chain.recognize(image, language: "en")
        chain.abandon()
        XCTAssertEqual(chain.currentName, "bir", "başarılı okuma art arda sayacı sıfırlar")
        chain.abandon()
        chain.standDown()
        XCTAssertEqual(chain.currentName, "bir")
    }

    #if canImport(VisionKit)
    func testLiveTextLocaleMapping() {
        guard #available(iOS 16, macOS 13, *) else { return }
        XCTAssertEqual(LiveTextRescuer.locales(for: "en", supported: ["en-US", "fr-FR"]), ["en-US"])
        XCTAssertEqual(LiveTextRescuer.locales(for: "fr", supported: ["en-US", "fr-FR"]), ["fr-FR"])
        XCTAssertEqual(LiveTextRescuer.locales(for: "en-GB", supported: ["en-GB", "en-US"]), ["en-GB"])
        XCTAssertEqual(LiveTextRescuer.locales(for: "xx", supported: ["en-US"]), [])
    }

    /// Canlı Metin hizmeti bu süreçteki Vision'dan bağımsız okur. Hizmet bu makinede yoksa (CI sanal makinesi) atlanır.
    func testLiveTextRescuerReadsText() async throws {
        guard #available(iOS 16, macOS 13, *), LiveTextRescuer.isSupported else { throw XCTSkip("Canlı Metin yok") }
        let image = Self.textImage("Hold up, they talking about you?")
        let rescuer = LiveTextRescuer(waitMs: 15_000)
        let text: String
        do {
            text = try await Task.detached { try rescuer.recognize(image, language: "en").text }.value
        } catch {
            throw XCTSkip("Canlı Metin hizmeti yanıt vermedi: \(error)")
        }
        XCTAssertTrue(text.contains("talking"), text)
    }

    private static func textImage(_ text: String) -> CGImage {
        let width = 1384, height = 379
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let attributed = CFAttributedStringCreateMutable(nil, 0)!
        CFAttributedStringReplaceString(attributed, CFRange(location: 0, length: 0), text as CFString)
        let font = CTFontCreateWithName("Helvetica" as CFString, 48, nil)
        let range = CFRange(location: 0, length: CFStringGetLength(text as CFString))
        CFAttributedStringSetAttribute(attributed, range, kCTFontAttributeName, font)
        CFAttributedStringSetAttribute(attributed, range, kCTForegroundColorAttributeName, CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        let line = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: 60, y: 160)
        CTLineDraw(line, context)
        return context.makeImage()!
    }
    #endif
}
#endif
