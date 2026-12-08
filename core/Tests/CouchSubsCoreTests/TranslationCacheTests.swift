// SPDX-License-Identifier: AGPL-3.0-only

@testable import CouchSubsCore
import XCTest

/// Windows'taki TranslationCacheTests ile aynı durumlar.
final class TranslationCacheTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("couchsubs-cache-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func file(engine: String = "deepl") -> URL {
        TranslationCache.file(in: directory, engine: engine, source: "en", target: "tr")
    }

    func testTranslationsSurviveRestart() {
        let first = TranslationCache(file: file())
        first.store("Kapıyı kapat.", for: "Close the door.")
        first.store("ATREUS: Baba!", for: "ATREUS: Father!")

        let second = TranslationCache(file: file())
        XCTAssertEqual(second.value(for: "Close the door."), "Kapıyı kapat.")
        XCTAssertEqual(second.value(for: "ATREUS: Father!"), "ATREUS: Baba!")
        XCTAssertNil(second.value(for: "Run!"))
    }

    func testEnginesHaveSeparateFiles() {
        TranslationCache(file: file(engine: "deepl")).store("DeepL çevirisi", for: "Run!")
        XCTAssertNil(TranslationCache(file: file(engine: "apple")).value(for: "Run!"))
        XCTAssertEqual(file(engine: "apple").lastPathComponent, "v1-apple-en-tr.jsonl")
    }

    func testDistinctEngineIdsHaveIsolatedFiles() {
        for (first, other) in [
            ("local:qwen2.5:7b", "local:qwen2-5:7b"),
            ("local:model.a", "local:model_a"),
            ("opus-mt", "opus_mt")
        ] {
            XCTAssertNotEqual(file(engine: first), file(engine: other))
            let firstCache = TranslationCache.shared(in: directory, engine: first, source: "en", target: "tr")
            let otherCache = TranslationCache.shared(in: directory, engine: other, source: "en", target: "tr")
            XCTAssertFalse(firstCache === otherCache)
            firstCache.store("First model translation", for: "Run!")
            XCTAssertNil(otherCache.value(for: "Run!"))
        }
    }

    func testSpecialEngineFileNameMatchesWindows() {
        XCTAssertEqual(file(engine: "local:model.a").lastPathComponent,
                       "v1h-6b5f11ab62999719865a030d1fb7f93bbcf1184290b58d4d603d1bee6c03249c.jsonl")
    }

    func testLinesWithQuotesAndNewlinesRoundTrip() {
        let source = "KRATOS: \"Boy.\"\nATREUS: Yes?"
        TranslationCache(file: file()).store("KRATOS: \"Evlat.\"\nATREUS: Evet?", for: source)
        XCTAssertEqual(TranslationCache(file: file()).value(for: source), "KRATOS: \"Evlat.\"\nATREUS: Evet?")
    }

    func testLeastRecentlyUsedEntriesAreDropped() {
        let cache = TranslationCache(file: file(), limit: 10)
        for i in 0..<10 { cache.store("t\(i)", for: "s\(i)") }
        // s0 yeni kullanıldı; atılan en eskiler s1 ve sonrası olur.
        XCTAssertEqual(cache.value(for: "s0"), "t0")
        cache.store("t10", for: "s10")
        XCTAssertLessThanOrEqual(cache.count, 10)
        XCTAssertEqual(cache.value(for: "s0"), "t0")
        XCTAssertNil(cache.value(for: "s1"))
        XCTAssertEqual(cache.value(for: "s10"), "t10")
    }

    func testFileIsCompactedWhenItGrows() throws {
        let cache = TranslationCache(file: file(), limit: 5)
        for round in 0..<6 {
            for i in 0..<5 { cache.store("t\(i)-\(round)", for: "s\(i)") }
        }
        let lines = try String(contentsOf: file(), encoding: .utf8).split(separator: "\n")
        XCTAssertLessThanOrEqual(lines.count, 10)
        let reloaded = TranslationCache(file: file(), limit: 5)
        XCTAssertEqual(reloaded.value(for: "s3"), "t3-5")
    }

    func testBrokenLinesAreSkipped() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "[\"Run!\",\"Koş!\"]\nnot json\n[\"only one\"]\n".write(to: file(), atomically: true, encoding: .utf8)
        let cache = TranslationCache(file: file())
        XCTAssertEqual(cache.value(for: "Run!"), "Koş!")
        XCTAssertEqual(cache.count, 1)
    }

    func testEmptyValuesAreNotStored() {
        let cache = TranslationCache(file: file())
        cache.store("", for: "Run!")
        XCTAssertNil(cache.value(for: "Run!"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file().path))
    }

    func testMemoryOnlyCacheWorksWithoutFile() {
        let cache = TranslationCache()
        cache.store("Koş!", for: "Run!")
        XCTAssertEqual(cache.value(for: "Run!"), "Koş!")
    }

    func testSharedReturnsOneCachePerFile() {
        let a = TranslationCache.shared(in: directory, engine: "apple", source: "en", target: "tr")
        let b = TranslationCache.shared(in: directory, engine: "apple", source: "en", target: "tr")
        let c = TranslationCache.shared(in: directory, engine: "deepl", source: "en", target: "tr")
        XCTAssertTrue(a === b)
        XCTAssertFalse(a === c)
    }

    /// Okunamayan dosya yüklenmiş sayılmaz: izin geri gelince aynı önbellek dosyayı yeniden okur. Eskiden ilk hata
    /// yüklemeyi kalıcı olarak kapatıyor, diskteki çeviriler oturum boyunca boşa gidiyor ve dosya bellektekiyle eziliyordu.
    func testUnreadableFileIsRetriedAfterTheLockIsGone() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = file()
        try "[\"Run!\",\"Koş!\"]\n".write(to: url, atomically: true, encoding: .utf8)
        let permissions = try XCTUnwrap(
            FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)
        let cache = TranslationCache(file: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path) }
        XCTAssertNil(cache.value(for: "Run!"))
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
        XCTAssertEqual(cache.value(for: "Run!"), "Koş!")
    }

    /// Dosya okunamazken belleğe yazılan çeviriler izin geri gelince eski kayıtla ezilmez ve diske de yazılır.
    func testEntriesStoredWhileUnreadableSurviveReloadAndPersist() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = file()
        try "[\"Run!\",\"Eski\"]\n[\"Stay!\",\"Kal!\"]\n".write(to: url, atomically: true, encoding: .utf8)
        let permissions = try XCTUnwrap(
            FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)
        let cache = TranslationCache(file: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path) }
        cache.store("Yeni", for: "Run!")
        cache.store("Zıpla!", for: "Jump!")
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)

        XCTAssertEqual(cache.value(for: "Stay!"), "Kal!")
        XCTAssertEqual(cache.value(for: "Run!"), "Yeni")
        XCTAssertEqual(cache.value(for: "Jump!"), "Zıpla!")

        let reloaded = TranslationCache(file: url)
        XCTAssertEqual(reloaded.value(for: "Stay!"), "Kal!")
        XCTAssertEqual(reloaded.value(for: "Run!"), "Yeni")
        XCTAssertEqual(reloaded.value(for: "Jump!"), "Zıpla!")
    }
}
