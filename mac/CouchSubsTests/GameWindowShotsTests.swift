// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import CouchSubsCore
import SwiftUI
import XCTest
@testable import CouchSubs

/// #1479, #1616: önce/sonra görüntüsü (yalnız yerel: `COUCHSUBS_GAME_WINDOW_SHOTS` çıktı klasörü). Benzetilmiş masaüstünde
/// başlık çubuklu bir oyun penceresi (testdata/frames/gta6-telefon-sohbet-1.jpg) ve kullanıcının seçtiği 1200x242'lik saydam
/// altyazı alanı. Önce: telefon balonları altyazı alanına sığdırılıyor. Sonra: aynı öğeler oyun penceresinin üstündeki
/// katmanda (`GameWindowLayer` ile aynı çizim, `GamePhoneBlocks`), konumu `GameWindowPlacement` ile.
@MainActor
final class GameWindowShotsTests: XCTestCase {
    private let screen = CGSize(width: 1920, height: 1080)
    /// Benzetilen chiaki-ng penceresi (Core Graphics, nokta): 28 noktalık başlık çubuğu + 1440x810 oyun görüntüsü.
    private let window = CGRect(x: 380, y: 60, width: 1440, height: 838)
    private let titleBar: CGFloat = 28
    /// Kullanıcının seçtiği saydam altyazı alanı (#1616 günlüğündeki gibi 1200x242, telefonla çakışıyor).
    private let subtitleArea = CGRect(x: 360, y: 800, width: 1200, height: 242)

    /// Oyun karesindeki (1920x1080) kutu → pencerenin tamamına (başlık çubuğuyla okunan kare) oranlı kutu.
    private func box(_ l: Double, _ t: Double, _ r: Double, _ b: Double) -> TextBox {
        let h = Double(window.height), bar = Double(titleBar), game = h - bar
        return TextBox(left: l / 1920, top: (bar + t / 1080 * game) / h, right: r / 1920, bottom: (bar + b / 1080 * game) / h)
    }

    private func items() -> [ScreenTranslation.Item] {
        func item(_ source: String, _ tr: String, _ b: TextBox, bg: String, fg: String) -> ScreenTranslation.Item {
            var i = ScreenTranslation.Item(source: source, translation: tr, box: b, lineHeight: 0.034)
            i.style = PhoneTextStyle(background: bg, foreground: fg)
            return i
        }
        return [
            item("TO MY TRAILER! Comprendo?", "KARAVANIMA! Anladın mı?", box(1195, 285, 1440, 355), bg: "#F2F2F2", fg: "#2A2A2A"),
            item("Dropped that stuff off for you", "Eşyaları senin için bıraktım", box(1222, 465, 1515, 550), bg: "#D9E0F2", fg: "#2A2A2A"),
            item("New message", "Yeni mesaj", box(1245, 632, 1455, 672), bg: "#F2F2F2", fg: "#3F5BD8"),
            item("Thx amigo! U find anything else AND I MEAN ANYTHING u bring it 2 me",
                 "Sağ ol amigo! Başka bir şey bulursan, AMA HERHANGİ BİR ŞEY, bana getir",
                 box(1185, 705, 1500, 880), bg: "#FFFFFF", fg: "#222222"),
        ]
    }

    private func desktop(after: Bool) throws -> some View {
        let frame = try XCTUnwrap(NSImage(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("testdata/frames/gta6-telefon-sohbet-1.jpg")))
        let items = items()
        // Katmanın yeri: okunan kare (pencere boyu) pencerenin şimdiki çerçevesiyle aynı oranda.
        let layer = GameWindowPlacement.area(window: window, onScreen: true, captured: window.size, primaryScreenHeight: screen.height)
        XCTAssertNotNil(layer)
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(white: 0.16), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
            // Oyun penceresi: başlık çubuğu + görüntü.
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(Color.red).frame(width: 12, height: 12)
                    Circle().fill(Color.yellow).frame(width: 12, height: 12)
                    Circle().fill(Color.green).frame(width: 12, height: 12)
                    Spacer()
                    Text(verbatim: "chiaki-ng").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                    Spacer()
                }
                .padding(.horizontal, 10)
                .frame(height: titleBar)
                .background(Color(white: 0.22))
                Image(nsImage: frame).resizable().frame(width: window.width, height: window.height - titleBar)
            }
            .frame(width: window.width, height: window.height)
            .offset(x: window.minX, y: window.minY)
            if after {
                // Sonra: yerinde çevrilen öğeler oyun penceresinin üstündeki katmanda, kendi balonlarının yerinde.
                GamePhoneBlocks(items: items)
                    .frame(width: window.width, height: window.height)
                    .offset(x: window.minX, y: window.minY)
            }
            // Saydam altyazı alanı (kesik çizgi yalnız görüntüde yerini göstermek için).
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                VStack(spacing: 10) {
                    if !after {
                        // Önce: telefon balonları altyazı alanının içine (alanın telefon tarafına) sığdırılıyordu.
                        GamePhoneBlocks(items: items, panelFont: 46 * 0.55)
                    } else {
                        Spacer(minLength: 0)
                    }
                    Text(verbatim: "Donnie: Bunu sana borçluyum, kanka.")
                        .font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
                        .padding(.vertical, 8).padding(.horizontal, 22)
                        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                }
                .padding(.horizontal, 24).padding(.bottom, 8)
            }
            .frame(width: subtitleArea.width, height: subtitleArea.height)
            .offset(x: subtitleArea.minX, y: subtitleArea.minY)
            Text(verbatim: after ? "Sonra: telefon çevirisi oyun penceresinin üstünde, balonların yerinde" : "Önce: telefon çevirisi seçilen altyazı alanına sığdırılıyor")
                .font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                .padding(10).background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                .offset(x: 20, y: 14)
        }
        .frame(width: screen.width, height: screen.height)
    }

    func testRenderBeforeAndAfter() throws {
        guard let path = ProcessInfo.processInfo.environment["COUCHSUBS_GAME_WINDOW_SHOTS"] else {
            throw XCTSkip("COUCHSUBS_GAME_WINDOW_SHOTS verilmedi")
        }
        let root = URL(fileURLWithPath: path)
        for (name, after) in [("once", false), ("sonra", true)] {
            let renderer = ImageRenderer(content: try desktop(after: after))
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.nsImage)
            let tiff = try XCTUnwrap(image.tiffRepresentation)
            let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
            try png.write(to: root.appendingPathComponent("\(name)-mac.png"))
        }
    }
}
