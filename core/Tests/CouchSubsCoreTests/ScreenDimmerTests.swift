// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// "Ekranı Karart" durum makinesi (#1584). Windows ScreenDimmerTests.cs ve Android ScreenDimmerTest.kt aynı durumları koşar.
final class ScreenDimmerTests: XCTestCase {
    func testDimSavesBrightnessAndWakeRestoresIt() {
        var dimmer = ScreenDimmer()
        XCTAssertTrue(dimmer.dim(brightness: 0.8, translating: true))
        XCTAssertTrue(dimmer.isDimmed)
        XCTAssertEqual(dimmer.savedBrightness, 0.8)
        // İkinci basış bir şey değiştirmez; saklı parlaklık karartılmış değerle ezilmez.
        XCTAssertFalse(dimmer.dim(brightness: ScreenDimmer.dimmedBrightness, translating: true))
        XCTAssertEqual(dimmer.savedBrightness, 0.8)
        let wake = dimmer.wake(.touch)
        XCTAssertEqual(wake, ScreenDimmer.Wake(brightness: 0.8, reason: .touch))
        XCTAssertEqual(wake?.logLine, "ekran açıldı (dokunuldu)")
        XCTAssertFalse(dimmer.isDimmed)
        XCTAssertNil(dimmer.savedBrightness)
        // Kararmamış ekran yeniden açılmaz.
        XCTAssertNil(dimmer.wake(.touch))
        XCTAssertEqual(ScreenDimmer.dimmedLine(automatic: false), "ekran karartıldı (elle)")
    }

    func testDimNeedsTranslation() {
        var dimmer = ScreenDimmer()
        XCTAssertFalse(dimmer.dim(brightness: 0.5, translating: false))
        XCTAssertFalse(dimmer.isDimmed)
    }

    func testBackgroundWakes() {
        var dimmer = ScreenDimmer()
        XCTAssertTrue(dimmer.dim(brightness: 0.4, translating: true))
        let wake = dimmer.wake(.background)
        XCTAssertEqual(wake?.brightness, 0.4)
        XCTAssertEqual(wake?.logLine, "ekran açıldı (uygulama arka plana geçti)")
        XCTAssertFalse(dimmer.isDimmed)
    }

    func testTranslationStopWakes() {
        var dimmer = ScreenDimmer()
        XCTAssertTrue(dimmer.dim(brightness: nil, translating: true))
        let wake = dimmer.wake(.translationStopped)
        // Masaüstünde parlaklık hiç okunmaz: geri yüklenecek değer yok.
        XCTAssertEqual(wake, ScreenDimmer.Wake(brightness: nil, reason: .translationStopped))
        XCTAssertEqual(wake?.logLine, "ekran açıldı (çeviri durdu)")
    }

    func testAutoDimOncePerSession() {
        var dimmer = ScreenDimmer()
        XCTAssertFalse(dimmer.streamingStarted(autoDim: false, brightness: 0.7))
        XCTAssertTrue(dimmer.streamingStarted(autoDim: true, brightness: 0.7))
        XCTAssertEqual(ScreenDimmer.dimmedLine(automatic: true), "ekran karartıldı (çeviri başlayınca)")
        _ = dimmer.wake(.touch)
        // Kullanıcı açtı; bağlantı kopup yeniden gelince ekran yine kararmaz.
        XCTAssertFalse(dimmer.streamingStarted(autoDim: true, brightness: 0.7))
        XCTAssertFalse(dimmer.isDimmed)
        // Çeviri durup yeniden başlayınca yine kararır.
        XCTAssertNil(dimmer.wake(.translationStopped))
        XCTAssertTrue(dimmer.streamingStarted(autoDim: true, brightness: 0.6))
        XCTAssertEqual(dimmer.savedBrightness, 0.6)
    }

    func testHintMovesEachTime() {
        var dimmer = ScreenDimmer()
        var spots: [ScreenDimmer.HintSpot] = []
        for _ in 0..<3 {
            XCTAssertTrue(dimmer.dim(brightness: 1, translating: true))
            spots.append(dimmer.hintSpot)
            _ = dimmer.wake(.touch)
        }
        XCTAssertEqual(spots[0], ScreenDimmer.HintSpot(x: 0.5, y: 0.5))
        XCTAssertNotEqual(spots[0], spots[1])
        XCTAssertNotEqual(spots[1], spots[2])
        for spot in ScreenDimmer.hintSpots {
            XCTAssertTrue((0.1...0.9).contains(spot.x) && (0.1...0.9).contains(spot.y))
        }
        XCTAssertTrue(ScreenDimmer.allowedOnPhone(showsSubtitlesOnPhone: false))
        XCTAssertFalse(ScreenDimmer.allowedOnPhone(showsSubtitlesOnPhone: true))
    }
}
