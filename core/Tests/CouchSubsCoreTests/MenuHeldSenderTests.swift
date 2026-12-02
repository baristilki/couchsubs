// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import CouchSubsCore

/// Menü sırasında gelen altyazı (Windows MenuPausedSenderTests ve Android MenuHeldSenderTest ile aynı).
final class MenuHeldSenderTests: XCTestCase {
    private final class Sink: SubtitleSending {
        var sent: [String] = []
        var clears = 0
        func sendSubtitle(_ text: String, durationMs: Int, box: TextBox?, replaces: Bool) { sent.append(text) }
        func clear() { clears += 1 }
    }

    func testMenuLabelsAreNotSentAfterARealMenu() {
        let sink = Sink()
        var menu = false
        var time = 0
        var log: [String] = []
        let sender = MenuHeldSender(sink, inMenu: { menu }, log: { log.append($0) }, clock: { time })
        sender.sendSubtitle("Bir", durationMs: 15000, box: nil, replaces: false)
        menu = true
        time = 100
        sender.sendSubtitle("RESTORE DEFAULT", durationMs: 15000, box: nil, replaces: false)
        sender.clear()
        menu = false
        time = 3000
        sender.sendSubtitle("İki", durationMs: 15000, box: nil, replaces: false)
        XCTAssertEqual(sink.sent, ["Bir", "İki"])
        XCTAssertEqual(sink.clears, 1)
        XCTAssertTrue(log.contains { $0.contains("menü sırasında bekletildi") && $0.contains("RESTORE DEFAULT") })
    }

    /// #1240: karanlık balık tutma sahnesinde tuş ipucu ve görev yazısı birlikte belirince menü sanılıyordu; o sırada gelen
    /// konuşma satırı TV'ye hiç gitmiyordu. Satır bekletilir, menü kapanınca (yeni satır gelmese de) gönderilir.
    func testDialogueDuringAFalseMenuReachesTheTv() {
        let sink = Sink()
        var menu = true
        var time = 0
        var log: [String] = []
        let sender = MenuHeldSender(sink, inMenu: { menu }, log: { log.append($0) }, clock: { time })
        XCTAssertTrue(sender.poll())
        time = 400
        sender.sendSubtitle("Lucia: Balık yine kaçtı.", durationMs: 15000, box: nil, replaces: false)
        time = 900
        sender.sendSubtitle("Jason: Sabret biraz, gelecek.", durationMs: 15000, box: nil, replaces: false)
        XCTAssertEqual(sink.sent, [])
        menu = false
        time = 1500
        XCTAssertFalse(sender.poll())
        XCTAssertEqual(sink.sent, ["Lucia: Balık yine kaçtı.", "Jason: Sabret biraz, gelecek."])
        XCTAssertTrue(log.contains { $0.contains("menü kapanınca gönderildi") && $0.contains("Jason") })
    }

    /// #1240 (Windows beta.118, Xbox, GTA 6 ara sahnesi, günlük 2026-12-01 19:37:02-19:37:05): ekran yazıları menü sanıldı
    /// (3187 ms); "Evet, tamam." ve "Hey, evet, ver onu." bekletildi, menü kapanınca yalnız sonuncusu gitti. Bekletilen
    /// bütün konuşma satırları sırayla gönderilir.
    func testEveryHeldDialogueLineIsSentInOrderAfterAFalseMenu() {
        let sink = Sink()
        var menu = true
        var time = 0
        var log: [String] = []
        let sender = MenuHeldSender(sink, inMenu: { menu }, log: { log.append($0) }, clock: { time })
        XCTAssertTrue(sender.poll())
        time = 825
        sender.sendSubtitle("Evet, tamam.", durationMs: 15000, box: nil, replaces: false)
        time = 2051
        sender.sendSubtitle("Hey, evet, ver onu.", durationMs: 15000, box: nil, replaces: false)
        menu = false
        time = 3187
        XCTAssertFalse(sender.poll())
        XCTAssertEqual(sink.sent, ["Evet, tamam.", "Hey, evet, ver onu."])
        XCTAssertFalse(log.contains { $0.contains("gönderilmedi") })
    }

    /// #1240 günlüğü (19:44-19:45): kısa satırlar ("N'aber, Jay?", "Tabii.") konuşma süzgecinden düşmez.
    func testShortDialogueLinesAreNotDroppedAfterAFalseMenu() {
        let sink = Sink()
        var menu = true
        var time = 0
        let sender = MenuHeldSender(sink, inMenu: { menu }, log: { _ in }, clock: { time })
        sender.poll()
        time = 1704
        sender.sendSubtitle("N'aber, Jay?", durationMs: 15000, box: nil, replaces: false)
        menu = false
        time = 2859
        sender.poll()
        menu = true
        time = 10_000
        sender.poll()
        time = 10_566
        sender.sendSubtitle("Tabii.", durationMs: 15000, box: nil, replaces: false)
        time = 11_488
        sender.sendSubtitle("Tabii komisyonumu isterim ama ne olursa olsun,", durationMs: 15000, box: nil, replaces: false)
        sender.sendSubtitle("RESTORE DEFAULT", durationMs: 15000, box: nil, replaces: false)
        sender.sendSubtitle("Resume Game", durationMs: 15000, box: nil, replaces: false)
        menu = false
        time = 11_766
        sender.poll()
        XCTAssertEqual(sink.sent, ["N'aber, Jay?", "Tabii.", "Tabii komisyonumu isterim ama ne olursa olsun,"])
    }

    func testSpokenLine() {
        for (text, spoken) in [("Evet, tamam.", true), ("N'aber, Jay?", true), ("Tabii.", true), ("Of, siktir-", true),
                               ("Yukarıda, anlıyor musun,", true), ("Lucia: bak", true), ("RESTORE DEFAULT", false),
                               ("Resume Game", false), ("1.00km", false), ("$500.", false)] {
            XCTAssertEqual(SilenceWatch.isSpokenLine(text), spoken, text)
        }
    }

    /// #1240 uçtan uca: ipucu ve görev yazısı birlikte belirip dedektör menü sandı; altyazı alanında konuşan adıyla satır
    /// okundu (SubtitlePipeline.onDialogue) → menü biter, satır TV'ye hemen gider.
    func testPromptAndMissionWithDialogueStillSendsTheLine() {
        var pixels = [UInt8](repeating: 70, count: 640 * 360 * 4)
        for (column, row, width) in [(26, 15, 3), (12, 16, 8), (1, 1, 3)] {
            for y in (row * 20 + 3)..<(row * 20 + 17) {
                for x in (column * 20)..<((column + width) * 20) {
                    let value: UInt8 = [2, 3].contains((y - row * 20) % 6) && x % 5 < 2 ? 240 : 24
                    let p = (y * 640 + x) * 4
                    (pixels[p], pixels[p + 1], pixels[p + 2]) = (value, value, value)
                }
            }
        }
        let image = ScreenTextDetectorTests.image(pixels, width: 640, height: 360)
        let detector = ScreenTextDetector()
        for time in stride(from: 0, through: 400, by: ScreenTextDetector.sampleIntervalMs) {
            detector.sample(image, now: time, excluded: [])
        }
        XCTAssertTrue(detector.inMenu)
        let sink = Sink()
        let sender = MenuHeldSender(sink, inMenu: { detector.inMenu }, log: { _ in }, clock: { 450 })
        XCTAssertTrue(sender.poll())
        detector.noteDialogue(now: 450)
        sender.sendSubtitle("Lucia: Balık yine kaçtı.", durationMs: 15000, box: nil, replaces: false)
        XCTAssertEqual(sink.sent, ["Lucia: Balık yine kaçtı."])
    }

    func testOldHeldLineIsNotSentAfterALongMenu() {
        let sink = Sink()
        var menu = true
        var time = 0
        let sender = MenuHeldSender(sink, inMenu: { menu }, log: { _ in }, clock: { time })
        sender.sendSubtitle("Lucia: Balık yine kaçtı.", durationMs: 15000, box: nil, replaces: false)
        menu = false
        time = 10_000
        sender.poll()
        XCTAssertEqual(sink.sent, [])
    }

    func testShortMenuSendsEveryHeldLineAtOnce() {
        let sink = Sink()
        var menu = true
        var time = 0
        let sender = MenuHeldSender(sink, inMenu: { menu }, log: { _ in }, clock: { time })
        sender.sendSubtitle("Bir", durationMs: 15000, box: nil, replaces: false)
        time = 100
        sender.sendSubtitle("İki", durationMs: 15000, box: nil, replaces: false)
        menu = false
        time = 200
        sender.poll()
        XCTAssertEqual(sink.sent, ["Bir", "İki"])
    }
}
