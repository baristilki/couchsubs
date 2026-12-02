// SPDX-License-Identifier: AGPL-3.0-only

@testable import CouchSubsCore
import Foundation
import XCTest

/// Yazı tanımanın bozuk okuması (`ScreenTextNoise.isGarbled`): tireli sözcük ve "Mc"/"Mac" adı bozuk sayılmaz. Kurallar
/// ortak deneme dosyasından (Fixtures/garbled-reads.json; Windows GarbledReadTests.cs ve Android GarbledReadTest.kt aynı
/// dosyayı okur).
final class GarbledReadTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Case: Decodable { let text: String; let garbled: Bool }
        let garbled: [Case]
    }

    func testGarbledReadings() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("garbled-reads.json")
        for vector in try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url)).garbled {
            XCTAssertEqual(ScreenTextNoise.isGarbled(TextLine(vector.text, box: nil)), vector.garbled, vector.text)
        }
    }
}
