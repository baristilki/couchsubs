// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// #1555, #1385: kısa satırlara sarılmış cümle (GTA 6 haritasının dar kartı, başlığı okunmamış) tek paragraf çevrilir; menü
/// sütunu ve tuş etiketleri satır satır kalır. Ortak deneme dosyası Fixtures/wrapped-card.json (Windows WrappedCardTests.cs,
/// Android WrappedCardTest.kt aynı dosyayı okur).
final class WrappedCardTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Line: Decodable { let text: String; let box: [Double] }
        struct Case: Decodable { let name: String; let lines: [Line]; let wrapped: Bool; let groups: [[String]] }
        let cases: [Case]
    }

    @MainActor
    func testWrappedCardLinesStayOneParagraph() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("wrapped-card.json")
        let vectors = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        for vector in vectors.cases {
            let lines = vector.lines.map {
                TextLine($0.text, box: TextBox(left: $0.box[0], top: $0.box[1], right: $0.box[2], bottom: $0.box[3]))
            }
            XCTAssertEqual(RegionWatcher.wrappedRun(lines) != nil, vector.wrapped, vector.name)
            XCTAssertEqual(RegionWatcher.autoGroups(lines).map(\.paragraphs), vector.groups, vector.name)
        }
    }
}
