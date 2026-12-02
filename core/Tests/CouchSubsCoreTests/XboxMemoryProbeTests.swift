// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import VideoToolbox
import XCTest
@testable import CouchSubsCore

/// iPhone 1.0.15 Xbox bellek ölçümü (#1568): Xbox karesi 2560×1440, VideoToolbox'ın iki düzlemli 420f (YUV) arabelleği;
/// uygulama onu `VTCreateCGImageFromCVPixelBuffer` ile CGImage yapar (XboxStreamSession.image). Telefon araması bu kareyle
/// çok kez koşulup bellek (`phys_footprint`) ölçülür. Uzun ölçüm yalnız `COUCHSUBS_MEMORY_PROBE` ile koşar.
final class XboxMemoryProbeTests: XCTestCase {
    /// Xbox çözücüsünün verdiği gibi kare: havuzdan IOSurface'lı 420f arabellek (BT.709), VideoToolbox CGImage'ı.
    final class XboxDecoder {
        let bgra: PhoneMemoryProbeTests.Decoder
        let pool: CVPixelBufferPool
        let transfer: VTPixelTransferSession
        let width: Int, height: Int

        init?(width: Int = 2560, height: Int = 1440) {
            guard let bgra = PhoneMemoryProbeTests.Decoder(width: width, height: height) else { return nil }
            self.bgra = bgra
            self.width = width
            self.height = height
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var made: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &made)
            var session: VTPixelTransferSession?
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
            guard let made, let session else { return nil }
            pool = made
            transfer = session
        }

        /// Kaynaktan bir kez 420f arabellek yapılır (çözücünün çıktısı gibi); her turda ondan CGImage alınır.
        func buffer(from image: CGImage, dim: Double = 1) -> CVPixelBuffer? {
            guard let source = bgra.buffer(from: image, dim: dim) else { return nil }
            var out: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
            guard let out else { return nil }
            CVBufferSetAttachment(out, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(out, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(out, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
            guard VTPixelTransferSessionTransferImage(transfer, from: source, to: out) == noErr else { return nil }
            return out
        }

        /// Uygulamadaki gibi: 420f arabellekten VideoToolbox CGImage'ı.
        static func image(_ buffer: CVPixelBuffer) -> CGImage? {
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
            return image
        }
    }

    enum Work: String { case phone, notice, screen }

    /// `xbox`: 2560×1440 420f kare (yoksa 1920×1080 BGRA, PS5 gibi). `pooled`: her tur kendi autorelease havuzunda (yoksa
    /// ana iş parçacığındaki gibi havuzsuz).
    static func measure(rounds: Int, every: Int = 50, xbox: Bool, scaled: Bool = false, work: Work, pooled: Bool) async throws -> [Int] {
        let names = ["gta6-telefon-ana-1", "gta6-telefon-sohbet-1", "gta6-telefon-ana-2", "gta6-01-lucia"]
        let images = try names.map(PhoneMemoryProbeTests.source)
        let make: (CGImage, Double) -> CVPixelBuffer?
        let scaler = XboxFrameScaler()
        let image: (CVPixelBuffer) -> CGImage? = scaled ? { scaler.image(from: $0) } : XboxDecoder.image
        if xbox {
            guard let decoder = XboxDecoder() else { throw XCTSkip("CVPixelBufferPool kurulamadı") }
            make = { decoder.buffer(from: $0, dim: $1) }
        } else {
            guard let decoder = PhoneMemoryProbeTests.Decoder() else { throw XCTSkip("CVPixelBufferPool kurulamadı") }
            make = { decoder.buffer(from: $0, dim: $1) }
        }
        let buffers = images.flatMap { image in [1.0, 0.3].compactMap { make(image, $0) } }
        guard buffers.count == images.count * 2 else { throw XCTSkip("kare yapılamadı") }
        let label = "\(xbox ? scaled ? "Xbox 2560→1920" : "Xbox 2560" : "PS5 1920") \(work.rawValue) \(pooled ? "havuzlu" : "havuzsuz")"
        return await Task.detached(priority: .userInitiated) { () -> [Int] in
            let tracker = GamePhoneTracker()
            let card = TextBox(left: 0.62, top: 0.80, right: 0.84, bottom: 0.86)
            var samples = [SessionHealth.footprintMB()]
            for i in 0..<rounds {
                let step = {
                    guard let frame = image(buffers[i % buffers.count]) else { return }
                    switch work {
                    case .phone: _ = PhoneMemoryProbeTests.round(tracker, frame, now: i * GamePhoneTracker.intervalMs)
                    case .notice: _ = NoticeCard.sampler(frame)(card)
                    case .screen: _ = GamePhonePixels(frame)
                    }
                }
                if pooled { autoreleasepool(invoking: step) } else { step() }
                if (i + 1) % every == 0 { samples.append(SessionHealth.footprintMB()) }
            }
            print("BELLEK \(label) (MB, her \(every) turda): \(samples)")
            return samples
        }.value
    }

    func testLongProbe() async throws {
        guard ProcessInfo.processInfo.environment["COUCHSUBS_MEMORY_PROBE"] != nil else { throw XCTSkip("uzun bellek ölçümü kapalı") }
        let rounds = Int(ProcessInfo.processInfo.environment["COUCHSUBS_MEMORY_ROUNDS"] ?? "") ?? 300
        for work in [Work.notice, .phone, .screen] {
            _ = try await Self.measure(rounds: rounds, xbox: false, work: work, pooled: false)
            _ = try await Self.measure(rounds: rounds, xbox: true, work: work, pooled: false)
            _ = try await Self.measure(rounds: rounds, xbox: true, scaled: true, work: work, pooled: false)
        }
    }

    /// Uygulamadaki altyazı hattı (`SubtitlePipeline.process`, ana iş parçacığında): telefon araması ve bildirim kartı
    /// açık (GTA 6), okuma Vision'la; okumaya karenin sağında bir blok eklenir (bildirim kartı araması koşsun).
    final class RightBlockReader: TextReader, @unchecked Sendable {
        let vision = VisionReader()
        func read(_ image: CGImage) throws -> String { try readLines(image, deep: false).text }
        func readLines(_ image: CGImage, deep: Bool) throws -> Reading {
            let read = (try? vision.readLines(image, deep: false)) ?? .empty
            return Reading(lines: read.lines + [TextLine("Lucia: Got ur ring", box: TextBox(left: 0.72, top: 0.40, right: 0.95, bottom: 0.55))])
        }
    }

    final class Quiet: TextTranslator, @unchecked Sendable {
        func translate(_ text: String) async throws -> String { "Yüzüğünü aldım" }
    }

    final class Sink: SubtitleSending {
        func sendSubtitle(_ text: String, durationMs: Int, box: TextBox?, replaces: Bool) {}
        func clear() {}
    }

    @MainActor
    static func measurePipeline(rounds: Int, every: Int = 25, xbox: Bool, scaled: Bool = false, notice: Bool) async throws -> [Int] {
        let names = ["gta6-telefon-ana-1", "gta6-telefon-sohbet-1", "gta6-telefon-ana-2", "gta6-01-lucia"]
        let images = try names.map(PhoneMemoryProbeTests.source)
        let make: (CGImage, Double) -> CVPixelBuffer?
        let scaler = XboxFrameScaler()
        let image: (CVPixelBuffer) -> CGImage? = scaled ? { scaler.image(from: $0) } : XboxDecoder.image
        if xbox {
            guard let decoder = XboxDecoder() else { throw XCTSkip("CVPixelBufferPool kurulamadı") }
            make = { decoder.buffer(from: $0, dim: $1) }
        } else {
            guard let decoder = PhoneMemoryProbeTests.Decoder() else { throw XCTSkip("CVPixelBufferPool kurulamadı") }
            make = { decoder.buffer(from: $0, dim: $1) }
        }
        let buffers = images.flatMap { image in [1.0, 0.3].compactMap { make(image, $0) } }
        var now = 1_000_000
        let pipeline = SubtitlePipeline(reader: RightBlockReader(), translator: Quiet(), server: Sink(), clock: { now })
        pipeline.holdReadings = false
        pipeline.findsPhone = true
        pipeline.findsNoticeCards = notice
        let region = CropRegion(top: 0.62, bottom: 0.97, left: 0.14, right: 0.86)
        var samples = [SessionHealth.footprintMB()]
        for i in 0..<rounds {
            let frame = autoreleasepool { image(buffers[i % buffers.count]) }
            guard let frame else { continue }
            await pipeline.process(frame, region: region, capturedAt: now)
            now += 400
            if (i + 1) % every == 0 { samples.append(SessionHealth.footprintMB()) }
        }
        print("BELLEK hat \(xbox ? scaled ? "Xbox 2560→1920" : "Xbox 2560" : "PS5 1920") kart \(notice ? "açık" : "kapalı") (MB, her \(every) turda): \(samples)")
        return samples
    }

    @MainActor
    func testPipelineProbe() async throws {
        guard ProcessInfo.processInfo.environment["COUCHSUBS_MEMORY_PROBE"] != nil else { throw XCTSkip("uzun bellek ölçümü kapalı") }
        let rounds = Int(ProcessInfo.processInfo.environment["COUCHSUBS_MEMORY_ROUNDS"] ?? "") ?? 150
        _ = try await Self.measurePipeline(rounds: rounds, xbox: false, notice: true)
        _ = try await Self.measurePipeline(rounds: rounds, xbox: true, notice: false)
        _ = try await Self.measurePipeline(rounds: rounds, xbox: true, notice: true)
        _ = try await Self.measurePipeline(rounds: rounds, xbox: true, scaled: true, notice: true)
    }

    /// Okuma hattı, telefon araması ve önizleme kareleri bir süre tutunca her karenin bellekteki payı: eski yolda her Xbox
    /// karesi (420f → BGRA) yeni bir 2560×1440 kopyadır; yeni yolda kareler havuzdaki 1920×1080 arabelleklerdir.
    func testHeldFramesProbe() throws {
        guard ProcessInfo.processInfo.environment["COUCHSUBS_MEMORY_PROBE"] != nil else { throw XCTSkip("uzun bellek ölçümü kapalı") }
        let source = try PhoneMemoryProbeTests.source("gta6-telefon-sohbet-1")
        let xbox = try XCTUnwrap(XboxDecoder())
        let buffers = (0..<4).compactMap { _ in xbox.buffer(from: source) }
        for scaled in [false, true] {
            let scaler = XboxFrameScaler()
            var held: [CGImage] = []
            let before = SessionHealth.footprintMB()
            for i in 0..<40 {
                autoreleasepool {
                    let frame = scaled ? scaler.image(from: buffers[i % buffers.count]) : XboxDecoder.image(buffers[i % buffers.count])
                    // Karenin noktaları okunur (telefon araması gibi): tembel çevrilen kare de belleğe çıkar.
                    if let frame { _ = GamePhonePixels(frame, width: 64, height: 36); held.append(frame) }
                }
            }
            let after = SessionHealth.footprintMB()
            print("BELLEK tutulan kare \(scaled ? "Xbox 2560→1920 havuz" : "Xbox 2560 eski yol"): \(held.count) kare, \(before) → \(after) MB")
            held.removeAll()
        }
    }

    /// Xbox karesi okuma hattına PS5 karesi gibi gider: 2560×1440 420f → 1920×1080 BGRA, aynı renk uzayı, aynı görüntü
    /// (#1568). Havuz dolunca kare atlanır, yeni büyük kopya açılmaz.
    func testScalerGivesPs5SizedBgraFrames() throws {
        XCTAssertEqual(XboxFrameScaler.targetSize(width: 2560, height: 1440).width, 1920)
        XCTAssertEqual(XboxFrameScaler.targetSize(width: 2560, height: 1440).height, 1080)
        XCTAssertEqual(XboxFrameScaler.targetSize(width: 1920, height: 1080).width, 1920)
        XCTAssertEqual(XboxFrameScaler.targetSize(width: 1280, height: 720).width, 1280)
        XCTAssertEqual(XboxFrameScaler.targetSize(width: 3840, height: 2160).height, 1080)
        let source = try PhoneMemoryProbeTests.source("gta6-telefon-sohbet-1")
        let xbox = try XCTUnwrap(XboxDecoder())
        let buffer = try XCTUnwrap(xbox.buffer(from: source))
        let scaler = XboxFrameScaler()
        let frame = try XCTUnwrap(scaler.image(from: buffer))
        XCTAssertEqual(frame.width, 1920)
        XCTAssertEqual(frame.height, 1080)
        // iPhone'daki PS5 karesinin biçimi (1.0.15 günlüğü: "kare biçimi: kCGColorSpaceCoreMedia709, 8/32 bit, BGRA (32 küçük
        // uçlu), alfa 6").
        XCTAssertEqual(FrameColor.describe(frame), "kCGColorSpaceCoreMedia709, 8/32 bit, BGRA (32 küçük uçlu), alfa 6")
        // Görüntü aynı: küçük ağda noktaların parlaklığı doğrudan 1920×1080 çizilen karenin ortalamada aynısı (YUV'a gidip
        // gelme ve küçültme payı).
        let ps5 = try XCTUnwrap(PhoneMemoryProbeTests.Decoder()?.frame(from: source))
        let a = try XCTUnwrap(GamePhonePixels(frame, width: 96, height: 54)), b = try XCTUnwrap(GamePhonePixels(ps5, width: 96, height: 54))
        var total = 0
        for i in stride(from: 0, to: a.bytes.count, by: 4) {
            let la = 299 * Int(a.bytes[i]) + 587 * Int(a.bytes[i + 1]) + 114 * Int(a.bytes[i + 2])
            let lb = 299 * Int(b.bytes[i]) + 587 * Int(b.bytes[i + 1]) + 114 * Int(b.bytes[i + 2])
            total += abs(la - lb) / 1000
        }
        XCTAssertLessThanOrEqual(Double(total) / Double(a.bytes.count / 4), 6)
        // Okuma hattı kareleri bırakmazsa havuz sınırda durur: kare atlanır.
        var held: [CGImage] = [frame]
        for _ in 0..<(XboxFrameScaler.poolLimit + 4) { if let next = scaler.image(from: buffer) { held.append(next) } }
        XCTAssertLessThanOrEqual(held.count, XboxFrameScaler.poolLimit + 1)
    }
}
