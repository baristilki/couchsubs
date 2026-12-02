// SPDX-License-Identifier: AGPL-3.0-only
#if canImport(CoreGraphics)
import CoreGraphics
import XCTest
@testable import CouchSubsCore

private final class PackOnlyReader: TextReader, @unchecked Sendable {
    var texts: [String]
    init(_ texts: [String]) { self.texts = texts }
    func read(_ image: CGImage) throws -> String { texts.isEmpty ? "" : texts.removeFirst() }
}
private final class PackOnlySender: SubtitleSending {
    var sent: [String] = []
    var clears = 0
    func sendSubtitle(_ text: String, durationMs: Int, box: TextBox?, replaces: Bool) { sent.append(text) }
    func clear() { clears += 1 }
}
private final class PackOnlyTranslator: TextTranslator {
    var requested: [String] = []
    func translate(_ text: String) async throws -> String {
        requested.append(text)
        return "TR: " + GrowingLinesTests.rot13(text)
    }
}

/// "Yalnızca Oyun Paketi" (#1431): anahtar açıkken pakette eşleşmeyen okuma canlı çeviriye gitmez, kapalıyken gider;
/// paketler kullanılmıyorsa anahtar etkisizdir. Ortak deneme dosyası Fixtures/pack-only.json (Windows PackOnlyTests.cs
/// ve Android PackOnlyTest.kt aynı dosyayı okur).
@MainActor
final class PackOnlyTests: XCTestCase {
    private var image: CGImage {
        CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    private func fixture() throws -> [String: Any] {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("pack-only.json")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }

    private func active(_ item: [String: Any]) -> Bool {
        PackOnlyMode.active(gamePacks: item["gamePacks"] as! Bool, source: item["source"] as! String,
                            target: item["target"] as! String, packOnly: item["packOnly"] as! Bool)
    }

    func testModes() throws {
        for item in try fixture()["modes"] as! [[String: Any]] {
            XCTAssertEqual(active(item), item["active"] as! Bool, "\(item)")
            var settings = UserSettings()
            settings.gamePacks = item["gamePacks"] as! Bool
            settings.sourceLanguage = item["source"] as! String
            settings.targetLanguage = item["target"] as! String
            settings.packOnlySubtitles = item["packOnly"] as! Bool
            XCTAssertEqual(settings.usesPackOnlySubtitles, item["active"] as! Bool, "\(item)")
        }
    }

    func testPipeline() async throws {
        for item in try fixture()["pipeline"] as! [[String: Any]] {
            let name = item["name"] as! String
            let settings = item["settings"] as! [String: Any]
            let packs = settings["gamePacks"] as! Bool && settings["source"] as! String == "en" && settings["target"] as! String == "tr"
            let pack = item["pack"] as! [String: String]
            var reads: [String] = []
            for read in item["reads"] as! [[String: Any]] {
                reads += Array(repeating: read["text"] as! String, count: read["times"] as! Int)
            }
            let frameMs = item["frameMs"] as! Int
            var time = 0
            let translator = PackOnlyTranslator(), sender = PackOnlySender()
            var log: [String] = []
            let pipeline = SubtitlePipeline(reader: PackOnlyReader(reads), translator: translator, server: sender,
                                            clock: { time }, packOnly: active(settings))
            if packs { pipeline.packLookup = { pack[$0].map { PackMatch(text: $0, spoken: []) } } }
            pipeline.onLog = { log.append($0) }
            for _ in reads {
                await pipeline.process(image, region: CropRegion())
                await pipeline.waitForTranslations()
                time += frameMs
            }
            await pipeline.waitForTranslations()
            let shown = sender.sent.map { $0.hasPrefix("TR: ") ? GrowingLinesTests.rot13(String($0.dropFirst(4))) : $0 }
            let trace = "\(name)\nmotor: \(translator.requested)\ngösterilen: \(shown)\ntemizleme: \(sender.clears)\n"
                + log.joined(separator: "\n")
            let expect = item["expect"] as! [String: Any]
            XCTAssertEqual(translator.requested, expect["engineCalls"] as! [String], trace)
            XCTAssertEqual(shown, expect["shown"] as! [String], trace)
            XCTAssertGreaterThanOrEqual(sender.clears, expect["minClears"] as! Int, trace)
            XCTAssertEqual(log.contains { $0.contains("pakette yok, atlandı") }, expect["skippedLog"] as! Bool, trace)
        }
    }
}
#endif
