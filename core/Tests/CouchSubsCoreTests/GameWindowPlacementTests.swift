// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
@testable import CouchSubsCore
import XCTest

/// #1479, #1616: görüntü bir pencereden okunurken yerinde çevrilen öğeler o pencerenin üstünde, kendi yerinde çizilir.
/// Kaynak karedeki koordinat → ekran noktası, Retina, ekran düzeni ve pencere taşıma/küçültme (Windows:
/// GameWindowPlacementTests).
final class GameWindowPlacementTests: XCTestCase {
    /// chiaki-ng penceresi (Core Graphics, nokta): başlık çubuklu, 1280x748.
    private let window = CGRect(x: 100, y: 60, width: 1280, height: 748)
    private let primaryHeight: CGFloat = 1117

    func testAppliesOnlyWithTheSettingTheComputerScreenAndAWindowSource() {
        XCTAssertTrue(GameWindowPlacement.applies(enabled: true, showsOnComputer: true, readsWindow: true))
        XCTAssertFalse(GameWindowPlacement.applies(enabled: false, showsOnComputer: true, readsWindow: true))
        // Altyazı yalnız TV'de ya da OBS'de: saydam pencere yok.
        XCTAssertFalse(GameWindowPlacement.applies(enabled: true, showsOnComputer: false, readsWindow: true))
        // Görüntü PS5/Xbox bağlantısından: ekranda oyun penceresi yok.
        XCTAssertFalse(GameWindowPlacement.applies(enabled: true, showsOnComputer: true, readsWindow: false))
    }

    func testRetinaFrameMapsToTheWindowInPoints() {
        // ScreenCaptureKit kareyi Retina'da iki kat piksel verir (2560x1496); oran aynı, katman pencerenin noktalarında.
        let frame = CGSize(width: 2560, height: 1496)
        let area = GameWindowPlacement.area(window: window, onScreen: true, captured: window.size, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(area, CGRect(x: 100, y: primaryHeight - 808, width: 1280, height: 748))
        // Karedeki (1280, 748) pikseli pencerenin tam ortası.
        XCTAssertEqual(GameWindowPlacement.screenPoint(pixel: CGPoint(x: 1280, y: 748), frame: frame, in: window),
                       CGPoint(x: 740, y: 434))
    }

    func testPhoneBubbleBoxMapsInsideTheWindow() {
        let bubble = TextBox(left: 0.75, top: 0.25, right: 0.95, bottom: 0.5)
        let rect = GameWindowPlacement.screenRect(bubble, in: window)
        XCTAssertEqual(rect.minX, 1060, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 247, accuracy: 0.001)
        XCTAssertEqual(rect.width, 256, accuracy: 0.001)
        XCTAssertEqual(rect.height, 187, accuracy: 0.001)
    }

    func testMovedWindowCarriesTheBubble() {
        let bubble = TextBox(left: 0.7, top: 0.4, right: 0.9, bottom: 0.46)
        let before = GameWindowPlacement.screenRect(bubble, in: window)
        let after = GameWindowPlacement.screenRect(bubble, in: window.offsetBy(dx: 300, dy: -40))
        XCTAssertEqual(after.minX - before.minX, 300, accuracy: 0.001)
        XCTAssertEqual(after.minY - before.minY, -40, accuracy: 0.001)
        XCTAssertEqual(after.size.width, before.size.width, accuracy: 0.001)
        XCTAssertEqual(after.size.height, before.size.height, accuracy: 0.001)
    }

    func testSecondScreenAboveOrLeftKeepsTheSameTransform() {
        // Ana ekranın solundaki ekran: x eksi; ana ekranın üstündeki ekran: Core Graphics'te y eksi, AppKit'te ana ekranın üstü.
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(GameWindowPlacement.appKitFrame(left, primaryScreenHeight: 1080), CGRect(x: -1920, y: 0, width: 1920, height: 1080))
        let above = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        XCTAssertEqual(GameWindowPlacement.appKitFrame(above, primaryScreenHeight: 1080), CGRect(x: 0, y: 1080, width: 1920, height: 1080))
    }

    func testMinimizedOrOtherSpaceHidesTheLayer() {
        XCTAssertNil(GameWindowPlacement.area(window: window, onScreen: false, captured: window.size, primaryScreenHeight: primaryHeight))
        XCTAssertNil(GameWindowPlacement.area(window: nil, onScreen: true, captured: window.size, primaryScreenHeight: primaryHeight))
        XCTAssertNil(GameWindowPlacement.area(window: window, onScreen: true, captured: nil, primaryScreenHeight: primaryHeight))
    }

    func testResizedWindowWaitsForTheNewCapture() {
        // Pencere 4:3'e daraltıldı, okuma henüz eski boyda: oranlar uymuyor, katman o an çizilmez.
        let narrow = CGRect(x: 100, y: 60, width: 800, height: 600)
        XCTAssertNil(GameWindowPlacement.area(window: narrow, onScreen: true, captured: window.size, primaryScreenHeight: primaryHeight))
        // Aynı oranda büyütmede boylar farklı olsa da katman yeni yerde.
        let bigger = CGRect(x: 0, y: 25, width: 1920, height: 1122)
        XCTAssertNotNil(GameWindowPlacement.area(window: bigger, onScreen: true, captured: window.size, primaryScreenHeight: primaryHeight))
    }
}
