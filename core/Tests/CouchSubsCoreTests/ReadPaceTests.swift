// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import CouchSubsCore

/// iPhone'da altyazı okuması sınırsızdı (bir okuma bitince sıradaki kare hemen okunuyordu); telefon ısınıyordu (X, iPhone
/// 15 Pro). Okuma saniyede en çok 5, ısı yüksekken 2, kritikken 1 (Android ReadPaceTest ile aynı).
final class ReadPaceTests: XCTestCase {
    func testIntervalSlowsDownWithHeat() {
        XCTAssertEqual(ReadPace.intervalMs(thermal: 0), 200)
        XCTAssertEqual(ReadPace.intervalMs(thermal: 1), 200)
        XCTAssertEqual(ReadPace.intervalMs(thermal: 2), 500)
        XCTAssertEqual(ReadPace.intervalMs(thermal: 3), 1000)
        XCTAssertEqual(ReadPace.intervalMs(thermal: 6), 1000)
        XCTAssertEqual(ReadPace.thermalLevel(.serious), 2)
        XCTAssertEqual(ReadPace.thermalLevel(.critical), 3)
    }

    func testWaitIsRemainderOfIntervalAndNeverNegative() {
        XCTAssertEqual(ReadPace.waitMs(now: 1000, last: nil, thermal: 0), 0)
        XCTAssertEqual(ReadPace.waitMs(now: 1050, last: 1000, thermal: 0), 150)
        XCTAssertEqual(ReadPace.waitMs(now: 1300, last: 1000, thermal: 0), 0)
        XCTAssertEqual(ReadPace.waitMs(now: 1300, last: 1000, thermal: 2), 200)
        XCTAssertEqual(ReadPace.waitMs(now: 1300, last: 1000, thermal: 3), 700)
        // Saat geri gitti: beklenmez.
        XCTAssertEqual(ReadPace.waitMs(now: 900, last: 1000, thermal: 3), 0)
    }

    func testThermalLineNamesHeatPaceBackgroundAndSession() {
        XCTAssertEqual(ReadPace.thermalLine(thermal: 2, backgroundSeconds: 725, sessionMinutes: 40),
                       "ısı yüksek; okuma saniyede en çok 2; arka planda 12 dk 5 sn; oturum 40 dk")
        XCTAssertEqual(ReadPace.thermalLine(thermal: 3, backgroundSeconds: 42, sessionMinutes: 3),
                       "ısı kritik; okuma saniyede en çok 1; arka planda 42 sn; oturum 3 dk")
        XCTAssertEqual(ReadPace.thermalLine(thermal: 0, backgroundSeconds: nil, sessionMinutes: -1),
                       "ısı normal; okuma saniyede en çok 5; uygulama önde; oturum 0 dk")
    }
}
