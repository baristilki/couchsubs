// SPDX-License-Identifier: AGPL-3.0-only
#if canImport(CoreGraphics)
import CoreGraphics
import XCTest
@testable import CouchSubsCore

private final class LineReader: TextReader, @unchecked Sendable {
    var texts: [String]
    init(_ texts: [String]) { self.texts = texts }
    func read(_ image: CGImage) throws -> String { texts.isEmpty ? "" : texts.removeFirst() }
}
private final class LineSender: SubtitleSending {
    var sent: [String] = []
    func sendSubtitle(_ text: String, durationMs: Int, box: TextBox?, replaces: Bool) { sent.append(text) }
    func clear() {}
}
private final class LineTranslator: TextTranslator {
    var requested: [String] = []
    func translate(_ text: String) async throws -> String {
        requested.append(text)
        return "TR: " + text
    }
}

/// Yalnız ünlemden oluşan satır motora gitmez, aslı gösterilir (#1576; Windows InterjectionTests.cs, Android
/// InterjectionTest.kt aynı ortak deneme dosyasını, interjections.json, okur).
@MainActor
final class InterjectionTests: XCTestCase {
    private var image: CGImage {
        CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }

    func testSharedInterjectionCases() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("interjections.json")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let only = root["only"] as! [String], not = root["not"] as! [String]
        XCTAssertGreaterThan(only.count, 20)
        for text in only { XCTAssertTrue(Interjection.isOnly(text), text) }
        for text in not { XCTAssertFalse(Interjection.isOnly(text), text) }
    }

    private func run(_ line: String, showNames: Bool = true, pack: [String: String] = [:]) async -> (LineTranslator, LineSender, [String]) {
        var time = 0
        var log: [String] = []
        let translator = LineTranslator(), sender = LineSender()
        let pipeline = SubtitlePipeline(reader: LineReader(Array(repeating: line, count: 4)), translator: translator,
                                        server: sender, clock: { time })
        pipeline.packWait = 0; pipeline.cleanWait = 0; pipeline.holdReadings = true
        pipeline.showSpeakerNames = showNames
        pipeline.onLog = { log.append($0) }
        if !pack.isEmpty { pipeline.packLookup = { pack[$0].map { PackMatch(text: $0, spoken: []) } } }
        for _ in 0..<4 {
            await pipeline.process(image, region: CropRegion())
            await pipeline.waitForTranslations()
            time += 100
        }
        return (translator, sender, log)
    }

    func testInterjectionIsShownAsIsWithoutTheEngine() async {
        let (translator, sender, log) = await run("Hey!")
        XCTAssertEqual(translator.requested, [])
        XCTAssertEqual(sender.sent, ["Hey!"])
        XCTAssertTrue(log.contains { $0.contains("ünlem, aslı gösterildi") }, "\(log)")
    }

    func testSpeakerNameIsKeptOnInterjection() async {
        let (translator, sender, _) = await run("Lucia: Hey!")
        XCTAssertEqual(translator.requested, [])
        XCTAssertEqual(sender.sent, ["Lucia: Hey!"])
        let (_, unnamed, _) = await run("Lucia: Hey!", showNames: false)
        XCTAssertEqual(unnamed.sent, ["Hey!"])
    }

    func testPackTranslationDoesNotOverrideInterjection() async {
        let (translator, sender, _) = await run("Oh, hey.", pack: ["Oh, hey.": "Ah, selam."])
        XCTAssertEqual(translator.requested, [])
        XCTAssertEqual(sender.sent, ["Oh, hey."])
    }

    func testInterjectionWithWordsIsTranslated() async {
        let (translator, sender, _) = await run("Hey, wait up!")
        XCTAssertEqual(translator.requested, ["Hey, wait up!"])
        XCTAssertEqual(sender.sent, ["TR: Hey, wait up!"])
    }
}
#endif
