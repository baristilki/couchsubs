// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Ayarlar › Çıkış Ekranları (#1473): yer ve zemin alanı yalnız TV ve OBS'te; görünüm kartı (kalın yazı, önceki satırlar) her
/// seçimde görünür çünkü bilgisayar ve telefon ekranı da bu ayarlara uyar (Android: SubtitleTarget.usesPlacement).
final class SubtitleOutputTests: XCTestCase {
    func testPlacementOnlyForTVAndOBS() {
        XCTAssertTrue(SubtitleOutput.tv.usesPlacement)
        XCTAssertTrue(SubtitleOutput.both.usesPlacement)
        XCTAssertTrue(SubtitleOutput.obs.usesPlacement)
        XCTAssertFalse(SubtitleOutput.computer.usesPlacement)
    }

    func testEveryOutputShowsSubtitlesSomewhere() {
        // Önceki satırlar ayarı her seçimde bir ekranı etkiler: TV, bu ekran ya da OBS katmanı.
        for output in SubtitleOutput.allCases {
            XCTAssertTrue(output.showsOnTV || output.showsOnComputer || output == .obs, "\(output)")
        }
    }
}
