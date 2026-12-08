// SPDX-License-Identifier: AGPL-3.0-only
import XCTest
@testable import CouchSubsCore

/// Tuş ipucu sayılmış yazının simgesiz okunuşu da çevrilmez (GitHub #1576). Windows: LearnedPromptsTests.cs, Android:
/// LearnedPromptsTest.kt; üçü de learned-prompts.json'u okur.
final class LearnedPromptsTests: XCTestCase {
    private struct Vectors: Decodable {
        struct Step: Decodable {
            let text: String
            let drops: Bool
        }
        struct Case: Decodable {
            let name: String
            let steps: [Step]
        }
        struct ReadingCase: Decodable {
            let name: String
            let lines: [String]
            let kept: [String]
        }
        let cases: [Case]
        let readings: [ReadingCase]
    }

    /// Tek okumada ipucu atılınca aynı okumadaki kesik sözcük/simge kırıntısı da atılır (#1677).
    func testSharedReadings() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("learned-prompts.json")
        let vectors = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        XCTAssertFalse(vectors.readings.isEmpty)
        for item in vectors.readings {
            var memory = LearnedPrompts()
            let result = memory.filter(Reading(lines: item.lines.map { TextLine($0) }))
            XCTAssertEqual(result.lines.map(\.text), item.kept, item.name)
        }
    }

    func testSharedVectors() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("learned-prompts.json")
        let vectors = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
        XCTAssertFalse(vectors.cases.isEmpty)
        for item in vectors.cases {
            var memory = LearnedPrompts()
            for step in item.steps { XCTAssertEqual(memory.drops(step.text), step.drops, "\(item.name): \(step.text)") }
        }
    }

    /// Okumada simgesi bulunmuş satır kalır; ipucu atılır, sonraki karede simgesiz okunuşu da atılır.
    func testFilterRemembersAcrossReadings() {
        var memory = LearnedPrompts()
        let first = memory.filter(Reading(lines: [TextLine("(8) Investigate"), TextLine("We should go.")]))
        XCTAssertEqual(first.lines.map(\.text), ["We should go."])
        XCTAssertEqual(memory.removed, [])
        let second = memory.filter(Reading(lines: [TextLine("Investigate"), TextLine("Fine.")]))
        XCTAssertEqual(second.lines.map(\.text), ["Fine."])
        XCTAssertEqual(memory.removed, ["Investigate"])
    }

    func testOneEdit() {
        XCTAssertTrue(LearnedPrompts.oneEdit("equp", "equip"))
        XCTAssertTrue(LearnedPrompts.oneEdit("equip", "equip"))
        XCTAssertTrue(LearnedPrompts.oneEdit("rotote", "rotate"))
        XCTAssertFalse(LearnedPrompts.oneEdit("eqp", "equip"))
        XCTAssertFalse(LearnedPrompts.oneEdit("switch", "select"))
    }
}
