// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Ayar kaydı güvenle okunur (#1598 "ayarlarım sürekli sıfırlanıyor"; Windows SettingsFileTests ile aynı ilke): tanınmayan
/// ya da yanlış türde tek bir değer yalnız o alanı varsayılana döndürür; çözülemeyen kayıt silinmez, yana alınır.
final class SettingsRecoveryTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() { defaults = TestDefaults.make("couchsubs-settings-recovery") }

    private func custom() -> UserSettings {
        var settings = UserSettings()
        settings.targetLanguage = "de"
        settings.onlineTranslation = true
        settings.onlineEngine = .gemini
        settings.style.bold = !UserSettings().style.bold
        return settings
    }

    private func json(_ settings: UserSettings) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
    }

    func testUnknownAndWrongTypeValuesOnlyResetThoseFields() throws {
        var object = try json(custom())
        object["onlineEngine"] = "gelecekMotor"
        object["onlineTranslation"] = "evet"
        var style = try XCTUnwrap(object["style"] as? [String: Any])
        style["fontSize"] = "iri"
        style["nameColorMode"] = "rainbow"
        object["style"] = style
        defaults.set(try JSONSerialization.data(withJSONObject: object), forKey: StoreKey.settings)

        let loaded = try XCTUnwrap(UserSettings.loadSaved(from: defaults, key: StoreKey.settings))

        XCTAssertEqual(loaded.targetLanguage, "de")
        XCTAssertEqual(loaded.style.bold, custom().style.bold)
        XCTAssertEqual(loaded.onlineTranslation, UserSettings().onlineTranslation)
        XCTAssertEqual(loaded.style.fontSize, UserSettings().style.fontSize)
        XCTAssertNil(defaults.data(forKey: StoreKey.settings + UserSettings.corruptBackupSuffix))
    }

    func testCorruptRecordIsKeptAside() {
        let corrupt = Data("{\"targetLanguage\":\"de\",".utf8)
        defaults.set(corrupt, forKey: StoreKey.settings)

        XCTAssertNil(UserSettings.loadSaved(from: defaults, key: StoreKey.settings))
        XCTAssertEqual(defaults.data(forKey: StoreKey.settings + UserSettings.corruptBackupSuffix), corrupt)
    }

    func testMissingRecordIsFirstLaunch() {
        XCTAssertNil(UserSettings.loadSaved(from: defaults, key: StoreKey.settings))
        XCTAssertNil(defaults.data(forKey: StoreKey.settings + UserSettings.corruptBackupSuffix))
    }
}
