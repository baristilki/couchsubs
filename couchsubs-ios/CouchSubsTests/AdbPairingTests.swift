// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubs

/// Kablosuz hata ayıklama eşleştirmesinin SPAKE2'si (BoringSSL spake25519, adb'nin biçimi; #1433). Sabit rastgelelikle
/// bilinen sonuç: masaüstündeki (AdbPairingTests.Spake2KnownAnswerIsTheSameOnEveryPlatform) ve Android telefondaki
/// (AndroidTvTest.spake2KnownAnswerIsTheSameOnEveryPlatform) testlerde aynı değerler var. Masaüstü SPAKE2'si gerçek adb
/// aracının `adb pair`ıyla da eşleşiyor.
final class AdbPairingTests: XCTestCase {
    private func fixed(_ start: Int) -> [UInt8] { (0..<64).map { UInt8((start + $0 * 7) & 0xff) } }
    private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    func testSpake2KnownAnswerIsTheSameOnEveryPlatform() {
        let password = Array("482913".utf8)
        let alice = Spake2(alice: true, password: password, random64: fixed(1))
        let bob = Spake2(alice: false, password: password, random64: fixed(2))
        XCTAssertEqual(hex(alice.message), "d1ed638cd9b0bfb8b1dc1fa61c4d47183db47b412df512c3468ddf7833a0f390")
        XCTAssertEqual(hex(bob.message), "0155228786f88ac174f992f7371b1192cf4791e1e4c0c96c7c254a6bc7218455")
        let key = "7aca324d91796bc054ae97f5d3aa697cde6d68f398a0e856e71fb1ef7f75edf4ae9a96d7a59bf8c389f64f86dd0b86ec09ca452feba2691c9e37c48fd9384fc2"
        XCTAssertEqual(alice.finish(bob.message).map(hex), key)
        XCTAssertEqual(bob.finish(alice.message).map(hex), key)
    }

    func testWrongCodeGivesADifferentKey() {
        let alice = Spake2(alice: true, password: Array("123456".utf8))
        let bob = Spake2(alice: false, password: Array("654321".utf8))
        XCTAssertNotEqual(alice.finish(bob.message), bob.finish(alice.message))
        XCTAssertNil(alice.finish([UInt8](repeating: 0, count: 31)))
    }
}
