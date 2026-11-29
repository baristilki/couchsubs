// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import CouchSubsCore

/// Sinan Bey: #1300/#1320'den beri menü, görev kartı ve istem Türkçesi yanına ya da ikiz kutuya yazılıyordu; yer her okumada
/// boş alana göre yeniden seçildiği için ekranda kararlı durmuyordu. Varsayılan yine yerinde örtme: Türkçe özgün yazının
/// kendi dikdörtgenine, o kutunun ölçülen zemin renginde çizilir; simge ve kişi resmi örtülmez. Yanına yazma yalnız
/// "Menülerde Türkçeyi yanına yaz" açıkken (`RegionWatcher.writesBeside`). Gerçek GTA 6 menü/görev kartı kareleri
/// (testdata/frames, kayıtlı okumalar ocr/screen; yazı tanıma koşmaz). Windows (CoverInPlaceTests.cs) ve Android
/// (CoverInPlaceTest.kt) aynı kuralları sınar.
@MainActor
final class CoverInPlaceTests: XCTestCase {
    private struct Manifest: Decodable {
        struct Screen: Decodable { let clear: [[Double]]? }
        struct Frame: Decodable { let id: String; let file: String; let screen: Screen? }
        let frames: [Frame]
    }
    private struct Fixture: Decodable {
        struct Word: Decodable { let text: String; let box: [Double] }
        struct Line: Decodable { let text: String; let box: [Double]?; let confidence: Double?; let words: [Word]? }
        struct Area: Decodable { let id: String; let menu: Bool?; let region: [Double]; let lines: [Line] }
        let areas: [Area]
    }

    private static func box(_ v: [Double]) -> TextBox { TextBox(left: v[0], top: v[1], right: v[2], bottom: v[3]) }

    private struct Shot { let id: String; let image: CGImage; let clear: [TextBox]; let areas: [(region: CropRegion, reading: Reading, menu: Bool)] }

    private func shots() throws -> [Shot] {
        let directory = FrameReplayTests.directory
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: directory.appendingPathComponent("frames.json")))
        return try manifest.frames.compactMap { frame in
            guard let screen = frame.screen else { return nil }
            let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: directory.appendingPathComponent("ocr/screen/\(frame.id).json")))
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(directory.appendingPathComponent(frame.file) as CFURL, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let areas = fixture.areas.filter { !$0.lines.isEmpty }.map { area in
                (region: CropRegion(top: area.region[1], bottom: area.region[3], left: area.region[0], right: area.region[2]),
                 reading: Reading(lines: area.lines.map { line in
                     TextLine(line.text, box: line.box.map(Self.box), confidence: line.confidence,
                              words: line.words?.map { TextWord($0.text, box: Self.box($0.box)) })
                 }), menu: area.menu ?? false)
            }
            return Shot(id: frame.id, image: image, clear: (screen.clear ?? []).map(Self.box), areas: areas)
        }
    }

    private func blocks(_ shot: Shot, beside: Bool) -> [[RegionWatcher.Block]] {
        let screen = RegionWatcher.ScreenFrame(shot.image)
        return shot.areas.map { area in
            let crop = RegionCropper.crop(shot.image, to: area.region)
            let candidate = RegionWatcher.candidate(area.reading, in: area.region, frame: crop, auto: true, menu: area.menu,
                                                    styled: true, kind: area.menu ? .menu : nil, screen: screen, beside: beside)
            return candidate.blocks ?? []
        }
    }

    private static func intersects(_ a: TextBox, _ b: TextBox) -> Bool {
        min(a.right, b.right) > max(a.left, b.left) + 1.0 / 1920 && min(a.bottom, b.bottom) > max(a.top, b.top) + 1.0 / 1080
    }

    /// Varsayılan: her blok yerinde örtülür (yanına yazma ya da ikiz yok), örtü özgün yazının kendi yerinde (satır
    /// yüksekliğinin en çok yarısı sapma), zemin o kutudan ölçülmüş renk, simge ve kişi resmi açıkta; iki ardışık okuma aynı
    /// çizimi verir (her okumada yeniden karar yok).
    func testMenusCardsAndPromptsAreCoveredInPlaceByDefault() throws {
        let all = try shots()
        XCTAssertEqual(all.count, 3)
        for shot in all {
            let first = blocks(shot, beside: false)
            let second = blocks(shot, beside: false)
            XCTAssertEqual(first, second, "\(shot.id): ardışık okumalar farklı çizildi")
            var painted = 0
            for block in first.joined() {
                guard let paint = block.paint else { continue }
                painted += 1
                XCTAssertEqual(paint.mode, .cover, "\(shot.id)")
                XCTAssertNil(paint.twin, shot.id)
                XCTAssertNil(paint.spot, shot.id)
                XCTAssertTrue(paint.background.hasPrefix("#"), shot.id)
                let line = max(1e-6, block.lineHeight)
                XCTAssertLessThanOrEqual(abs(paint.cover.top - block.box.top) / line, 0.5, "\(shot.id): örtü yazının yerinde değil")
                XCTAssertLessThanOrEqual(abs(paint.cover.bottom - block.box.bottom) / line, 0.5, "\(shot.id): örtü yazının yerinde değil")
                for zone in shot.clear {
                    XCTAssertFalse(Self.intersects(paint.cover, zone), "\(shot.id): örtü simgeye/kişi resmine biniyor \(zone)")
                }
            }
            XCTAssertGreaterThan(painted, 3, shot.id)
        }
    }

    /// #1391 (beta.109, Windows): GTA 6 haritası menü sayılmayınca "Screen text" alanı menü türü almıyor, her grubun türü
    /// yazısından çıkıyordu; kartın kısa etiketleri ("MEDIUM", "TAKE VALUE", sekmeler) diğer sayılıp yanına, başlık ve
    /// açıklama yerinde örtülüyordu (günlükte aynı okumada "örtü … yan …"). Yanına yazma kapalıyken okumada arayüz yazısı
    /// varsa aynı okumanın bütün grupları yerinde örtülür; bir okumada örtü ile yan karışmaz. Aynı gerçek kareler, alan menü
    /// bilgisi olmadan.
    func testMapCardIsNotMixedWhenAreaIsNotAMenu() throws {
        var covered = 0
        for shot in try shots() {
            let screen = RegionWatcher.ScreenFrame(shot.image)
            for area in shot.areas {
                let crop = RegionCropper.crop(shot.image, to: area.region)
                let modes = (RegionWatcher.candidate(area.reading, in: area.region, frame: crop, auto: true, menu: false,
                                                     styled: true, kind: nil, screen: screen, beside: false).blocks ?? [])
                    .compactMap(\.paint?.mode)
                XCTAssertLessThanOrEqual(Set(modes).count, 1, "\(shot.id): \(modes)")
                if modes.count > 1, Set(modes) == [.cover] { covered += 1 }
            }
        }
        // Kartlı okumalar (başlık, açıklama, ayrıntı; görev listesi) yerinde örtülür.
        XCTAssertGreaterThanOrEqual(covered, 3)
    }

    /// #1391 (beta.109 fotoğraf 2 ve 4): kartın solundaki işaretin uzaklığı ("1.13 km") açıklamanın bir satırıyla aynı boyda
    /// ve hizada okununca o satıra katılıyordu; çeviriye "1,13 km kulübü" diye giriyor, örtü kartın dışına taşıyor, açıklama
    /// bölünüyordu. Gerçek harita kartı karesi; "4 ft" yazısının kutusu açıklamanın son satırıyla aynı boyda.
    func testDistanceBesideCardDoesNotJoinTheDescription() throws {
        let shot = try XCTUnwrap(try shots().first { $0.id == "gta6-harita-kart" })
        let area = shot.areas[0]
        let row = try XCTUnwrap(area.reading.lines.first { $0.text == "summer wear." }?.box)
        let lines = area.reading.lines.map { line -> TextLine in
            guard line.text == "4 ft", let box = line.box else { return line }
            return TextLine(line.text, box: TextBox(left: box.left, top: row.top, right: box.right, bottom: row.bottom),
                            confidence: line.confidence)
        }
        let made = RegionWatcher.candidate(Reading(lines: lines), in: area.region, frame: RegionCropper.crop(shot.image, to: area.region),
                                           auto: true, menu: area.menu, styled: true, kind: area.menu ? .menu : nil,
                                           screen: RegionWatcher.ScreenFrame(shot.image), beside: false)
        XCTAssertFalse(made.paragraphs.contains { $0.contains("ft") }, "\(made.paragraphs)")
        XCTAssertTrue(made.paragraphs.contains { $0.contains("summer wear.") }, "\(made.paragraphs)")
        // Kartın sol kenarı alanın %13'ünde; örtü onun solundaki işarete taşımaz.
        let cardLeft = area.region.left + 0.12 * (area.region.right - area.region.left)
        for block in made.blocks ?? [] {
            if let paint = block.paint { XCTAssertGreaterThanOrEqual(paint.cover.left, cardLeft) }
        }
    }

    func testReadWithUiTextCoversItsLabelsToo() {
        XCTAssertEqual(RegionWatcher.inPlaceKinds([.mission, .other], beside: false), [nil, nil])
        XCTAssertEqual(RegionWatcher.inPlaceKinds([.other, .other], beside: false), [.other, .other])
        XCTAssertEqual(RegionWatcher.inPlaceKinds([.mission, .other], beside: true), [.mission, .other])
    }

    /// #1391: satırın saklı kipi yan iken yeni ölçüm onu yerinde örtüyorsa (yanına yazma kapalı) örtü kazanır; önceden eski
    /// yan geri taşınıyordu, aynı satır başka alanda da ("Help: 1 satırın çizim kipi korundu", sonra "yan") yanına çiziliyordu.
    func testCoverInPlaceWinsOverRememberedBeside() {
        let box = TextBox(left: 0.4, top: 0.5, right: 0.5, bottom: 0.53)
        var beside = TextPaint(background: "#203040", pitch: 0.03, cover: box)
        beside.mode = .beside
        beside.spot = TextBox(left: 0.51, top: 0.5, right: 0.6, bottom: 0.53)
        let cover = TextPaint(background: "#203040", pitch: 0.03, cover: box)
        func block(_ paint: TextPaint) -> RegionWatcher.Block {
            RegionWatcher.Block(start: 0, count: 1, box: box, lineHeight: 0.03, paint: paint)
        }
        var memory: [String: RegionWatcher.RowPaint] = [:]
        _ = RegionWatcher.steadyPaints([block(beside)], texts: ["MEDIUM"], memory: &memory, map: false, inPlace: true)
        let now = RegionWatcher.steadyPaints([block(cover)], texts: ["MEDIUM"], memory: &memory, map: false, inPlace: true)
        XCTAssertEqual(now[0].paint?.mode, .cover)
        let again = RegionWatcher.steadyPaints([block(beside)], texts: ["MEDIUM"], memory: &memory, map: false, inPlace: true)
        XCTAssertEqual(again[0].paint?.mode, .cover)
        // Yanına yazma açıkken eski davranış: saklı yan korunur.
        var open: [String: RegionWatcher.RowPaint] = [:]
        _ = RegionWatcher.steadyPaints([block(beside)], texts: ["MEDIUM"], memory: &open, map: false)
        XCTAssertEqual(RegionWatcher.steadyPaints([block(cover)], texts: ["MEDIUM"], memory: &open, map: false)[0].paint?.mode, .beside)
    }

    /// "Menülerde Türkçeyi yanına yaz" açıkken eski yerleşim (yanına yazma, ikiz kutu) sürer.
    func testBesideStaysAvailableAsAnOption() throws {
        let modes = try shots().flatMap { blocks($0, beside: true).joined().compactMap(\.paint?.mode) }
        print("yanına yazma açık: \(Dictionary(grouping: modes, by: \.rawValue).mapValues(\.count))")
        XCTAssertTrue(modes.contains { $0 != .cover }, "\(modes)")
    }

    func testOnlyUiKindsAreCoveredScenesKeepTheirKind() {
        XCTAssertNil(RegionWatcher.inPlaceKind(.menu, beside: false))
        XCTAssertNil(RegionWatcher.inPlaceKind(.mission, beside: false))
        XCTAssertNil(RegionWatcher.inPlaceKind(.help, beside: false))
        // Oyun dünyasındaki tabela ve sahne yazısı (#1300) türünü korur.
        XCTAssertEqual(RegionWatcher.inPlaceKind(.other, beside: false), .other)
        XCTAssertEqual(RegionWatcher.inPlaceKind(.menu, beside: true), .menu)
        var twin = TextPaint(background: "#203040", pitch: 0.03, cover: TextBox(left: 0.1, top: 0.1, right: 0.3, bottom: 0.13))
        twin.mode = .twin
        twin.twin = TextBox(left: 0.4, top: 0.1, right: 0.6, bottom: 0.2)
        twin.spot = TextBox(left: 0.41, top: 0.11, right: 0.59, bottom: 0.14)
        let covered = RegionWatcher.coveredInPlace(twin)
        XCTAssertEqual(covered.mode, .cover)
        XCTAssertEqual(covered.cover, twin.cover)
        XCTAssertEqual(covered.background, "#203040")
        XCTAssertNil(covered.twin)
        XCTAssertNil(covered.spot)
    }

    /// Ayar dört platformda aynı adla ve kapalı gelir; eski kayıtlarda yoktur.
    func testSettingDefaultsOffAndDecodesFromOldRecords() throws {
        XCTAssertFalse(UserSettings().screenTextBeside)
        let old = try JSONDecoder().decode(UserSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(old.screenTextBeside)
        var on = UserSettings()
        on.screenTextBeside = true
        let back = try JSONDecoder().decode(UserSettings.self, from: JSONEncoder().encode(on))
        XCTAssertTrue(back.screenTextBeside)
    }
}
