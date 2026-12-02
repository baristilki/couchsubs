// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// #1385: hazır alanın kenarından taşan yazı yarım çevrilmez. GTA 6 haritasının görev kartı mesaj alanına taşınca
/// açıklamanın kesik satırları ("motel room.", "cklace as") tek başına çevrilip açıklamanın ortasına küçük örtülerle
/// biniyordu; yardım alanı Hikâye listesinin yalnız ilk satırlarını çeviriyordu. Ortak deneme dosyası
/// Fixtures/preset-edge.json (Windows PresetEdgeTests.cs, Android PresetEdgeTest.kt aynı dosyayı okur).
final class PresetEdgeTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Line: Decodable { let text: String; let box: [Double]; let cut: Bool? }
        struct Messages: Decodable { let name: String; let lines: [Line] }
        struct Help: Decodable { let name: String; let list: Bool; let lines: [Line] }
        let messages: [Messages]
        let help: [Help]
    }

    private func vectors() throws -> Vectors {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("preset-edge.json")
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    private func line(_ l: Vectors.Line) -> TextLine {
        TextLine(l.text, box: TextBox(left: l.box[0], top: l.box[1], right: l.box[2], bottom: l.box[3]))
    }

    private let messages = GameAreaPresets.areas("GTA 6").first { $0.id == GameAreaPresets.phoneId }!
    private let help = GameAreaPresets.areas("GTA 6").first { $0.id == GameAreaPresets.helpId }!

    @MainActor
    func testCutParagraphAtTheMessagesEdge() throws {
        for vector in try vectors().messages {
            let lines = vector.lines.map(line)
            XCTAssertEqual(RegionWatcher.presetCut(lines, region: messages.region), vector.lines.map { $0.cut ?? false },
                           vector.name)
            let candidate = RegionWatcher.candidate(Reading(lines: lines), in: messages.region, styled: true, kind: .phone)
            let joined = candidate.paragraphs.joined(separator: " ")
            for item in vector.lines {
                XCTAssertEqual(joined.contains(item.text), !(item.cut ?? false), "\(vector.name): \(item.text) in \(joined)")
            }
        }
    }

    @MainActor
    func testListRunningOutOfTheHelpArea() throws {
        for vector in try vectors().help {
            let lines = vector.lines.map(line)
            XCTAssertEqual(RegionWatcher.listCutAtAreaBottom(lines, region: help.region), vector.list, vector.name)
            let candidate = RegionWatcher.candidate(Reading(lines: lines), in: help.region, styled: true, kind: .help)
            XCTAssertEqual(candidate.paragraphs.isEmpty, vector.list, vector.name)
        }
    }
}
