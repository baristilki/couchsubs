// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import ImageIO
import XCTest
@testable import CouchSubsCore

/// #1654: TV, GTA 6 telefonunun liste kartlarında kişi resmi yerine tarayıcının bozuk resim simgesini çiziyordu. Boş,
/// kesik, base64 olmayan, CRC'si bozuk ya da sıfır boyutlu resim TV'ye gönderilmez (TV de aynı ölçütle çizmez); düzgün
/// resim gider. Windows ListImageTests.cs ve Android PhoneListCardTest.brokenListImagesAreNotSent ile aynı kurallar.
final class ListImageTests: XCTestCase {
    /// 4×4 renkli PNG (TV testindeki avatar, scripts/tv-phone-bubbles.test.js).
    private let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEElEQVR4nGM4YaMBRwzEcQDxwxLBXOwG1wAAAABJRU5ErkJggg=="

    private func uri(_ bytes: [UInt8]) -> String { ButtonIcons.pngDataPrefix + Data(bytes).base64EncodedString() }

    func testBrokenListImagesAreNotSent() throws {
        XCTAssertTrue(ButtonIcons.isPngDataURI(png))
        let bytes = [UInt8](try XCTUnwrap(Data(base64Encoded: String(png.dropFirst(ButtonIcons.pngDataPrefix.count)))))
        var badCRC = bytes
        badCRC[badCRC.count - 20] ^= 1
        let zeroWidth = [UInt8](ButtonIcons.png([], stride: 0, x: 0, y: 0, width: 0, height: 4))
        let bad: [String?] = [
            nil, "", "data:image/png;base64,", "data:image/png;base64,AA", String(png.dropLast(8)),
            png.replacingOccurrences(of: "data:image/png", with: "data:image/jpeg"),
            png.replacingOccurrences(of: "iVBOR", with: "iV\nBOR"), png + "AAAA", uri(Array(bytes.dropLast(12))), uri(badCRC),
            uri(zeroWidth), ButtonIcons.pngDataPrefix + "iVBORw0KGgo" + String(repeating: "A", count: 89),
        ]
        for image in bad {
            XCTAssertFalse(ButtonIcons.isPngDataURI(image), "geçersiz resim geçerli sayıldı: \(image ?? "nil")")
            var row = ScreenPhoneCard.ListRow(name: "Lucia", preview: "NE?!! Hâlâ...")
            row.avatar = image
            row.badge = image
            let json = SubtitleServer.json(row)
            XCTAssertNil(json["avatar"], "geçersiz avatar gönderildi: \(image ?? "nil")")
            XCTAssertNil(json["badge"], "geçersiz rozet gönderildi: \(image ?? "nil")")
        }
        var good = ScreenPhoneCard.ListRow(name: "Lucia", preview: "NE?!! Hâlâ...")
        good.avatar = png
        good.badge = png
        XCTAssertEqual(SubtitleServer.json(good)["avatar"] as? String, png)
        XCTAssertEqual(SubtitleServer.json(good)["badge"] as? String, png)
    }

    /// Kesilen avatar eksiksiz PNG: ImageIO çözer, boyu ve rengi doğru; boş kutu resim vermez.
    func testCutAvatarDecodes() throws {
        let image = try XCTUnwrap(TextPainter.portraitImage(TextBox(left: 0, top: 0, right: 1, bottom: 1), width: 200, height: 100,
                                                             largest: PhoneListLook.avatarMax) { x, _ in x < 100 ? (128, 64, 32) : (10, 20, 30) })
        XCTAssertTrue(ButtonIcons.isPngDataURI(image))
        let data = try XCTUnwrap(Data(base64Encoded: String(image.dropFirst(ButtonIcons.pngDataPrefix.count))))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(decoded.width, 48)
        XCTAssertEqual(decoded.height, 24)
        XCTAssertNil(TextPainter.portraitImage(TextBox(left: 0.5, top: 0.5, right: 0.5, bottom: 0.5), width: 200, height: 100) { _, _ in (0, 0, 0) })
        XCTAssertTrue(ButtonIcons.isPngDataURI(TextPainter.portraitImage(TextBox(left: 0.5, top: 0.5, right: 0.52, bottom: 0.54),
                                                                         width: 200, height: 100,
                                                                         largest: PhoneListLook.avatarMax) { _, _ in (18, 52, 86) }))
    }
}
