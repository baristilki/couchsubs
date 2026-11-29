// SPDX-License-Identifier: AGPL-3.0-only
// Konsol Xbox seçiliyken ana ekran ve bildirim metinleri "PS5" demez; PS5 seçiliyken metinler değişmez (#1470).
// ConsoleText Mac ve iPhone'da ortak (iPhone projesi XboxText.swift'i de derler).

import XCTest
@testable import CouchSubs

final class ConsoleTextTests: XCTestCase {
    private func both(_ text: (Bool) -> String, file: StaticString = #filePath, line: UInt = #line) {
        let xbox = text(true), ps5 = text(false)
        XCTAssertTrue(xbox.contains("Xbox"), xbox, file: file, line: line)
        XCTAssertFalse(xbox.contains("PS5"), xbox, file: file, line: line)
        XCTAssertTrue(ps5.contains("PS5"), ps5, file: file, line: line)
        XCTAssertFalse(ps5.contains("Xbox"), ps5, file: file, line: line)
    }

    func testXboxTextsNameTheXbox() {
        both { ConsoleText.readyBody(xbox: $0) }
        both { ConsoleText.tourStart(xbox: $0) }
        both { ConsoleText.pictureStoppedTitle(xbox: $0, seconds: 12) }
        both { ConsoleText.pictureStoppedMessage(xbox: $0) }
        both { ConsoleText.screenNoPicture(xbox: $0) }
        both { ConsoleText.connectionLost(xbox: $0) }
    }

    func testPS5TextsStayTheSame() {
        XCTAssertEqual(ConsoleText.readyBody(xbox: false), String(localized: "Open the game on the PS5, then start."))
        XCTAssertEqual(ConsoleText.connectionLost(xbox: false), String(localized: "PS5 connection lost"))
        XCTAssertTrue(ConsoleText.pictureStoppedTitle(xbox: true, seconds: 12).contains("12"))
    }

    /// Yeni Xbox anahtarlarının Türkçesi katalogda: Türkçe ekranda İngilizce kalmasın.
    func testXboxKeysHaveTurkish() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CouchSubs/Resources/Localizable.xcstrings")
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        let expected = [
            "Open the game on the Xbox, then start.": "Xbox'ta oyunu aç, sonra başlat.",
            "The Xbox picture hasn't arrived for %lld seconds.": "Xbox görüntüsü %lld saniyedir gelmiyor.",
            "Couldn't capture the screen: no picture from the Xbox yet.": "Ekran yakalanamadı: Xbox'tan henüz görüntü gelmedi.",
            "Xbox connection lost": "Xbox bağlantısı koptu",
        ]
        for (key, tr) in expected {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], key)
            let value = ((entry["localizations"] as? [String: Any])?["tr"] as? [String: Any])
                .flatMap { $0["stringUnit"] as? [String: Any] }?["value"] as? String
            XCTAssertEqual(value, tr, key)
        }
    }
}
