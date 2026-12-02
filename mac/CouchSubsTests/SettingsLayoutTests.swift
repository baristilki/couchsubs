// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import XCTest
@testable import CouchSubs

/// Sadeleştirilmiş Ayarlar: eski bölümlere giden her bağlantı yeni yere çıkar; uygulamada eski bölüm adıyla açan çağrı
/// kalmaz; "Ayarlar yenilendi" notu yeni kurulumda gösterilmez.
@MainActor
final class SettingsLayoutTests: XCTestCase {
    /// Mac'in eski dokuz bölümü (SettingsSection) ve beklenen yeni yerleri.
    private let legacy: [(String, SettingsGroup, SettingsSubpage?)] = [
        ("basics", .translation, nil), ("appearance", .subtitles, nil), ("advanced", .advanced, nil), ("area", .reading, nil),
        ("packs", .translation, .packs), ("dubbing", .translation, .dubbing), ("outputs", .subtitles, nil),
        ("shortcuts", .reading, .shortcuts), ("console", .devices, nil),
    ]

    func testEveryLegacySectionOpensItsNewPlace() {
        XCTAssertEqual(Set(legacy.map(\.0)), Set(SettingsGroup.legacySections.map(\.id)))
        for (id, group, page) in legacy {
            let destination = SettingsDestination.of(legacySection: id)
            XCTAssertEqual(destination?.group, group, id)
            XCTAssertEqual(destination?.page, page, id)
            if let page { XCTAssertEqual(page.group, group, id) }
            XCTAssertEqual(SettingsDestination.of(legacySection: id.uppercased())?.group, group, id)
        }
        XCTAssertNil(SettingsDestination.of(legacySection: "profile"))
    }

    func testOpenSettingsWithLegacyIdShowsTheNewPlace() {
        let model = AppModel(services: FakeServices(), store: MemoryStore(), defaults: .isolated())
        for (id, group, page) in legacy {
            model.showSettings = false
            model.openSettings(legacySection: id)
            XCTAssertTrue(model.showSettings, id)
            XCTAssertEqual(model.settingsSection, group, id)
            XCTAssertEqual(model.settingsSubpage, page, id)
        }
        // Bölümü açmak açık kalmış alt sayfayı kapatır.
        model.openSettings(.translation, page: .packs)
        model.openSettings(.devices)
        XCTAssertNil(model.settingsSubpage)
    }

    func testEverySubpageBelongsToAMainSection() {
        for page in SettingsSubpage.allCases { XCTAssertTrue(SettingsGroup.main.contains(page.group), page.rawValue) }
        XCTAssertEqual(SettingsGroup.advanced.navGroup, .app)
        for group in SettingsGroup.main { XCTAssertEqual(group.navGroup, group) }
    }

    /// Uygulama kaynaklarında eski bölüm adlarıyla açan çağrı ve eski ayar yolunu gösteren metin kalmamalı.
    func testNoLinkUsesAnOldSection() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CouchSubs")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        XCTAssertFalse(files.isEmpty)
        let oldCalls = try NSRegularExpression(pattern: #"openSettings\(\.(basics|appearance|area|packs|dubbing|outputs|shortcuts|console)\b"#)
        let oldPaths = ["Settings › Advanced › On-screen", "Settings › Game packs", "Settings › Picture source", "Settings › Console.",
                        "Settings › Consoles", "under Keyboard shortcuts", "SettingsSection"]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            XCTAssertNil(oldCalls.firstMatch(in: text, range: range), file.lastPathComponent)
            for path in oldPaths { XCTAssertFalse(text.contains(path), "\(file.lastPathComponent): \(path)") }
        }
    }

    func testLayoutNoticeIsSeenAfterSetup() {
        let model = AppModel(services: FakeServices(), store: MemoryStore(), defaults: .isolated())
        model.settings.settingsLayoutNoticeSeen = false
        model.step = .test
        model.step = .done
        XCTAssertTrue(model.settings.settingsLayoutNoticeSeen)
    }

    func testRestoreAdvancedDefaultsKeepsOtherSettings() {
        var settings = UserSettings()
        settings.misreadWaitMs = 0
        settings.fastSubtitleDetection = !UserSettings().fastSubtitleDetection
        settings.style.fontSize = 40
        let restored = settings.restoringAdvancedDefaults()
        XCTAssertEqual(restored.misreadWaitMs, UserSettings().misreadWaitMs)
        XCTAssertEqual(restored.fastSubtitleDetection, UserSettings().fastSubtitleDetection)
        XCTAssertEqual(restored.style.fontSize, 40)
    }
}
