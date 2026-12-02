// SPDX-License-Identifier: AGPL-3.0-only

@testable import CouchSubsCore
import Foundation
import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Yazı tanımanın altyazıda yaptığı iki okuma hatası (GTA 6): Latin satırda tek tük Kiril/Yunan harf ve iki kez okunan
/// konuşan adı. Kurallar ortak deneme dosyasından (Fixtures/ocr-misreads.json; Windows OcrMisreadTests.cs ve Android
/// OcrMisreadTest.kt aynı dosyayı okur).
final class OcrMisreadTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Pair: Decodable { let `in`: String; let out: String }
        struct Line: Decodable { let read: String; let requested: String }
        let latin: [Pair]
        let repeatedName: [Pair]
        let pipeline: [Line]
    }

    private func vectors() throws -> Vectors {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("ocr-misreads.json")
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    func testStrayLookalikeLettersBecomeLatin() throws {
        for vector in try vectors().latin { XCTAssertEqual(LatinLookalikes.fold(vector.in), vector.out, vector.in) }
    }

    func testRepeatedSpeakerNameIsCollapsed() throws {
        for vector in try vectors().repeatedName {
            XCTAssertEqual(SpeakerPrefix.collapsingRepeatedName(vector.in), vector.out, vector.in)
        }
    }

    #if canImport(CoreGraphics)
    /// Altyazı hattı okumayı çevirmeden önce düzeltir: çevirmene adsız, Latin harfli cümle gider.
    @MainActor
    func testPipelineTranslatesTheCorrectedLine() async throws {
        for vector in try vectors().pipeline {
            var time = 0
            let image = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
            let translator = MisreadTranslator()
            let frames = Array(repeating: vector.read, count: 6)
            let pipeline = SubtitlePipeline(reader: MisreadReader(frames), translator: translator, server: MisreadSender(),
                                            clock: { time })
            for _ in frames {
                await pipeline.process(image, region: CropRegion())
                await pipeline.waitForTranslations()
                time += 150
            }
            XCTAssertEqual(translator.requested, [vector.requested], vector.read)
        }
    }
    #endif
}

#if canImport(CoreGraphics)
private final class MisreadReader: TextReader, @unchecked Sendable {
    var texts: [String]
    init(_ texts: [String]) { self.texts = texts }
    func read(_ image: CGImage) throws -> String { texts.isEmpty ? "" : texts.removeFirst() }
}
private final class MisreadSender: SubtitleSending {
    func sendSubtitle(_ text: String, durationMs: Int, box: TextBox?, replaces: Bool) {}
    func clear() {}
}
private final class MisreadTranslator: TextTranslator {
    var requested: [String] = []
    func translate(_ text: String) async throws -> String {
        requested.append(text)
        return "TR: " + text
    }
}
#endif
