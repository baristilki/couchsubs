// SPDX-License-Identifier: AGPL-3.0-only
#if canImport(CoreGraphics)
import CoreGraphics
import XCTest
@testable import CouchSubsCore

private final class TurkishReader: TextReader, @unchecked Sendable {
    var texts: [String]
    init(_ texts: [String]) { self.texts = texts }
    func read(_ image: CGImage) throws -> String { texts.isEmpty ? "" : texts.removeFirst() }
}
private final class TurkishSender: SubtitleSending {
    var sent: [String] = []
    func sendSubtitle(_ text: String, durationMs: Int, box: TextBox?, replaces: Bool) { sent.append(text) }
    func clear() {}
}
private final class TurkishTranslator: TextTranslator {
    var requested: [String] = []
    func translate(_ text: String) async throws -> String {
        requested.append(text)
        return "TR: " + text
    }
}

/// Ekranda zaten Türkçe olan satır çevrilmez (#289; Windows: TurkishTextTests.cs, Android: TurkishTextTest.kt).
@MainActor
final class TurkishTextTests: XCTestCase {
    private var image: CGImage {
        CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    func testTurkishLinesAreSure() {
        for text in ["Daha Sonra Güncelle", "Sistem Yazillml Güncellem€", "Lütfen bekleyin.", "Ekran görüntüsü kaydedildi",
                     "Yardımcı\nolabilir miyim, efendim?", "Merchant: Yardımcı olabilir miyim, efendim?"] {
            XCTAssertTrue(TurkishText.isSure(text), text)
        }
    }

    func testOtherLinesAreNotSure() {
        for text in ["Atatürk said we must defend the city.", "Herr Müller wants the system back online.",
                     "Play Grand Theft Auto V's Story Mode.", "Kurulum sirasmda PS5 sisteminizi kapatmayn."] {
            XCTAssertFalse(TurkishText.isSure(text), text)
        }
    }

    private func run(_ line: String, skipsTurkish: Bool = true) async -> (TurkishTranslator, TurkishSender) {
        var time = 0
        let translator = TurkishTranslator(), sender = TurkishSender()
        let pipeline = SubtitlePipeline(reader: TurkishReader(Array(repeating: line, count: 4)), translator: translator,
                                        server: sender, clock: { time })
        pipeline.skipsTurkish = skipsTurkish
        pipeline.packWait = 0; pipeline.cleanWait = 0; pipeline.holdReadings = true
        for _ in 0..<4 {
            await pipeline.process(image, region: CropRegion())
            await pipeline.waitForTranslations()
            time += 100
        }
        return (translator, sender)
    }

    func testTurkishLineIsNotSentToTheEngine() async {
        let (translator, sender) = await run("Daha Sonra Güncelle")
        XCTAssertEqual(translator.requested, [])
        XCTAssertEqual(sender.sent, [])
    }

    func testEnglishLineWithTurkishNameIsTranslated() async {
        let (translator, sender) = await run("Atatürk said no.")
        XCTAssertEqual(translator.requested, ["Atatürk said no."])
        XCTAssertEqual(sender.sent, ["TR: Atatürk said no."])
    }

    func testOtherTargetLanguageTranslatesTurkish() async {
        let (translator, _) = await run("Daha Sonra Güncelle", skipsTurkish: false)
        XCTAssertEqual(translator.requested, ["Daha Sonra Güncelle"])
    }

    /// PS5'in Türkçe menüsü (#1443): ortak deneme dosyası turkish-menu.json (Windows TurkishTextTests.cs, Android
    /// TurkishTextTest.kt). Harfleri düzleşmiş Türkçe satır Türkçe sayılır, İngilizce satır sayılmaz; çeviri Türkçe harfler
    /// düzleştirilerek aslıyla karşılaştırılır; tek başına okunmuş kısa kırıntı çizilmez.
    func testSharedTurkishMenuCases() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("turkish-menu.json")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        for text in root["turkish"] as! [String] { XCTAssertTrue(TurkishText.looksTurkish(text), text) }
        for text in root["english"] as! [String] { XCTAssertFalse(TurkishText.looksTurkish(text), text) }
        for pair in root["unchanged"] as! [[String]] { XCTAssertTrue(TurkishText.isUnchanged(pair[0], pair[1]), pair[0]) }
        for pair in root["changed"] as! [[String]] { XCTAssertFalse(TurkishText.isUnchanged(pair[0], pair[1]), pair[0]) }
        for text in root["stray"] as! [String] { XCTAssertTrue(StrayWord.isStray(text), text) }
        for text in root["notStray"] as! [String] { XCTAssertFalse(StrayWord.isStray(text), text) }
    }

    /// Konsolun Türkçe arayüzü (#1576): ortak deneme dosyası console-screen.json (Windows TurkishTextTests.cs, Android
    /// TurkishTextTest.kt). PS5'in Türkçe ana ekranı, oyun kartı ve ayarlarında Türkçe arayüz satırı en az iki; oyunun
    /// ekranında (PS5'in oyun sırasındaki Türkçe bildirimleriyle de) ve İngilizce ana ekranda ikiden az.
    func testSharedConsoleScreenCases() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("console-screen.json")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        func lines(_ screen: [String: Any]) -> Int {
            (screen["areas"] as! [[String]]).map(TurkishText.consoleLines).reduce(0, +)
        }
        for screen in root["console"] as! [[String: Any]] {
            XCTAssertGreaterThanOrEqual(lines(screen), TurkishText.consoleScreenLines, screen["name"] as! String)
        }
        for screen in root["game"] as! [[String: Any]] {
            XCTAssertLessThan(lines(screen), TurkishText.consoleScreenLines, screen["name"] as! String)
        }
    }
}
#endif
