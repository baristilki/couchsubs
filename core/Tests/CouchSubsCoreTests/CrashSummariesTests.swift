// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import CouchSubsCore

/// "Günlüğü gönder"in "=== çökme özetleri ===" bölümü (Fixtures/crash-section.json; Windows CrashSummariesTests.cs ve
/// Android CrashSummariesTest.kt aynı dosyayı okur).
final class CrashSummariesTests: XCTestCase {
    private struct Summary: Decodable { let name: String; let date: String; let text: String }
    private struct Case: Decodable {
        let note: String
        let now: String
        let maxCount: Int
        let maxBytes: Int
        let summaries: [Summary]
        let expected: String
    }

    private static func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)!
    }

    func testSharedSectionCases() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("crash-section.json")
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        XCTAssertGreaterThanOrEqual(cases.count, 4)
        for item in cases {
            let summaries = item.summaries.map { CrashSummary(name: $0.name, date: Self.date($0.date), text: $0.text) }
            XCTAssertEqual(CrashSummaries.section(summaries, now: Self.date(item.now), maxCount: item.maxCount, maxBytes: item.maxBytes),
                           item.expected, item.note)
        }
    }

    private struct EndFixture: Decodable {
        struct Last: Decodable { let before: String; let lines: [String]; let expectedAt: String; let expectedLine: String }
        struct Line: Decodable { let started: String; let lastAt: String?; let lastLine: String?; let expected: String }
        let lastLine: Last
        let lines: [Line]
    }

    /// "önceki oturum beklenmedik bitti" satırı dört platformda aynı (unexpected-end.json).
    func testUnexpectedEndLineMatchesOtherPlatforms() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("unexpected-end.json")
        let fixture = try JSONDecoder().decode(EndFixture.self, from: Data(contentsOf: url))
        let found = CrashSummaries.lastLogLine(fixture.lastLine.lines, before: Self.date(fixture.lastLine.before))
        XCTAssertEqual(found?.at, Self.date(fixture.lastLine.expectedAt))
        XCTAssertEqual(found?.line, fixture.lastLine.expectedLine)
        XCTAssertNil(CrashSummaries.lastLogLine(["satır", "[2026-11-30 12:00:00] sonra"], before: Self.date("2026-11-30 11:00:00")))
        for item in fixture.lines {
            XCTAssertEqual(CrashSummaries.unexpectedEndLine(started: Self.date(item.started), lastAt: item.lastAt.map(Self.date),
                                                            lastLine: item.lastLine), item.expected)
        }
    }

    func testRunMarkerReportsOnlyAfterUncleanExit() throws {
        let defaults = TestDefaults.make("run-marker")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("run-marker-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = folder.appendingPathComponent("altyazi.log")
        let start = Self.date("2026-11-30 11:42:00")
        XCTAssertNil(CrashSummaries.RunMarker.begin(defaults: defaults, logs: [log], now: start))
        try "[2026-11-30 11:42:07.519] ilk kare\n".write(to: log, atomically: true, encoding: .utf8)
        // Olağan kapanmadı: sonraki açılış satırı verir.
        XCTAssertEqual(CrashSummaries.RunMarker.begin(defaults: defaults, logs: [log], now: Self.date("2026-11-30 11:55:00")),
                       "önceki oturum beklenmedik bitti: başlangıç 2026-11-30 11:42:00, süre 7 sn, son satır: [2026-11-30 11:42:07.519] ilk kare")
        CrashSummaries.RunMarker.end(defaults: defaults)
        XCTAssertNil(CrashSummaries.RunMarker.begin(defaults: defaults, logs: [log], now: Self.date("2026-11-30 12:00:00")))
    }

    func testBigSummaryStaysUnderLimit() {
        let text = (1...20_000).map { "satır \($0) çökme ayrıntısı" }.joined(separator: "\n")
        let clipped = CrashSummaries.clip(text, maxBytes: CrashSummaries.maxBytes)
        XCTAssertLessThanOrEqual(clipped.utf8.count, CrashSummaries.maxBytes)
        XCTAssertTrue(clipped.hasPrefix("satır 1 çökme"))
        XCTAssertTrue(clipped.hasSuffix("satır 20000 çökme ayrıntısı"))
        XCTAssertTrue(clipped.contains("satır atlandı"))
    }

    func testSaveLoadAndPrune() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cokme-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        for index in 0..<12 {
            CrashSummaries.save("özet \(index)", kind: "deneme", date: now.addingTimeInterval(Double(index)), in: folder)
        }
        let loaded = CrashSummaries.load(from: folder, now: now.addingTimeInterval(60))
        XCTAssertEqual(loaded.count, CrashSummaries.keepFiles)
        XCTAssertFalse(loaded.contains { $0.text == "özet 0" })
        XCTAssertTrue(loaded.contains { $0.text == "özet 11" })
    }

    func testCombinedEndsWithCrashSection() {
        let text = LogShare.combined(header: "CouchSubs", logs: [], crashes: [
            CrashSummary(name: "CouchSubs-2026-11-30-101500.ips", date: Date(), text: "\"procPath\" : \"/Users/ali/Applications\""),
        ])
        XCTAssertTrue(text.contains("\n\n=== çökme özetleri ===\n\n--- CouchSubs-2026-11-30-101500.ips ("))
        XCTAssertTrue(text.contains("/Users/***/Applications"))
        XCTAssertFalse(text.contains("/ali/"))
        XCTAssertEqual(LogShare.combined(header: "x", logs: []), "x\n")
    }
}
