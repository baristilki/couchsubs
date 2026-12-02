// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import XCTest
@testable import CouchSubs

/// Sadeleştirilmiş Ayarlar (iPhone): beş bölüm dört platformla aynı sırada; eski bölüm kimliklerine giden her bağlantı
/// (ana ekran, uyarılar, hata ayıklama rotaları) yeni yerini açar, hiçbiri boşa düşmez.
final class SettingsRoutesTests: XCTestCase {
    func testMainSectionsFollowTheSharedGroups() {
        XCTAssertEqual(PhoneSettingsSection.main, [.translation, .subtitles, .reading, .devices, .app])
        XCTAssertEqual(PhoneSettingsSection.main.map(\.rawValue), SettingsGroup.main.map(\.rawValue))
        for group in SettingsGroup.allCases {
            XCTAssertEqual(PhoneSettingsSection(group).rawValue, group.rawValue)
        }
    }

    func testEveryLegacySectionOpensItsNewPlace() {
        let expected: [String: Route] = [
            "basics": .settingsPage(.translation),
            "appearance": .settingsPage(.subtitles),
            "advanced": .settingsPage(.advanced),
            "area": .settingsPage(.reading),
            "packs": .packs,
            "dubbing": .settingsPage(.dubbing),
            "outputs": .settingsPage(.subtitles),
            "console": .settingsPage(.devices),
            // Windows/Mac'teki Klavye Kısayolları telefonda yok; eski kimlik yine Okuma'yı açar.
            "shortcuts": .settingsPage(.reading),
        ]
        // Ortak eşlemedeki her eski bölüm karşılanıyor (eşlemeye yeni kimlik eklenirse bu test onu da ister).
        XCTAssertEqual(Set(SettingsGroup.legacySections.map(\.id)), Set(expected.keys))
        for (id, route) in expected {
            XCTAssertEqual(PhoneSettingsSection.route(legacy: id), route, id)
            XCTAssertEqual(PhoneSettingsSection.route(legacy: id.uppercased()), route, id)
        }
        XCTAssertNil(PhoneSettingsSection.route(legacy: "profile-old"))
    }

}
