// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import VideoToolbox
import XCTest
@testable import CouchSubsCore

/// iPhone 1.0.14 bellek ölçümü (#1488, #1490, #1492, #1494): telefon araması, uygulamadaki gibi VideoToolbox karesiyle
/// (IOSurface'lı CVPixelBuffer, BT.709 renk uzayı) ve runloop'suz Swift görevinde çok kez koşulup bellek
/// (`phys_footprint`) ölçülür. Uzun ölçüm yalnız `COUCHSUBS_MEMORY_PROBE` ortam değişkeniyle (simülatörde
/// `TEST_RUNNER_COUCHSUBS_MEMORY_PROBE=1`) koşar; kısa hâli her derlemede birikim olmadığını denetler.
final class PhoneMemoryProbeTests: XCTestCase {
    private static let frames = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../testdata/frames").standardizedFileURL

    static func source(_ name: String) throws -> CGImage {
        let url = frames.appendingPathComponent(name + ".jpg")
        guard let file = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(file, 0, nil) else { throw XCTSkip("gerçek kare yok: \(name)") }
        return image
    }

    /// Uygulamadaki çözücünün verdiği gibi kare: havuzdan IOSurface'lı BGRA arabellek, BT.709 ekleri, VideoToolbox CGImage'ı.
    final class Decoder {
        let pool: CVPixelBufferPool
        let width: Int, height: Int
        init?(width: Int = 1920, height: Int = 1080) {
            self.width = width
            self.height = height
            let attributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var made: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &made)
            guard let made else { return nil }
            pool = made
        }

        func frame(from image: CGImage, dim: Double = 1) -> CGImage? {
            guard let buffer = buffer(from: image, dim: dim) else { return nil }
            var out: CGImage?
            VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &out)
            return out
        }

        /// Havuzdan BGRA arabellek, kaynak resim içine çizilmiş.
        func buffer(from image: CGImage, dim: Double = 1) -> CVPixelBuffer? {
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { return nil }
            CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
            CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer),
               let context = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) {
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                if dim < 1 {
                    context.setFillColor(CGColor(gray: 0, alpha: 1 - dim))
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            return buffer
        }
    }

    /// Telefon aramasının iPhone'daki bir turu: izleyici (ana iş parçacığında koşan yol), altyazı hattının telefon araması,
    /// ekran ışığı ölçümü, kırpma ve iz (görevde koşan yol). Havuzsuz: 1.0.14'teki gibi.
    static func round(_ tracker: GamePhoneTracker, _ frame: CGImage, now: Int) -> Int {
        var found = 0
        if tracker.sample(frame, now: now).pose != nil { found += 1 }
        let search = ScreenPhoneCard.search(in: frame)
        if let pose = search.phone?.pose, GamePhoneGeometry.glow(frame, pose) != nil { found += 1 }
        let area = RegionCropper.crop(frame, to: CropRegion(top: 0.62, bottom: 0.97, left: 0.14, right: 0.86))
        found += RegionCropper.signature(of: area).count > 0 ? 0 : 1
        return found
    }

    static func measure(rounds: Int, pooled: Bool, every: Int = 25) async throws -> [Int] {
        let names = ["gta6-telefon-ana-1", "gta6-telefon-sohbet-1", "gta6-telefon-ana-2", "gta6-01-lucia"]
        let images = try names.map(source)
        guard let decoder = Decoder() else { throw XCTSkip("CVPixelBufferPool kurulamadı") }
        if let probe = decoder.frame(from: images[0]) { print("ölçüm karesi: \(FrameColor.describe(probe))") }
        return await Task.detached(priority: .userInitiated) { () -> [Int] in
            let tracker = GamePhoneTracker()
            var samples = [SessionHealth.footprintMB()]
            for i in 0..<rounds {
                // Yarısı karanlık (gece): kazanç ve ton eşitleme geçişleri de koşsun.
                let dim = i % 4 < 2 ? 1.0 : 0.3
                let work = {
                    guard let frame = decoder.frame(from: images[i % images.count], dim: dim) else { return }
                    _ = round(tracker, frame, now: i * GamePhoneTracker.intervalMs)
                }
                if pooled { autoreleasepool(invoking: work) } else { work() }
                if (i + 1) % every == 0 {
                    samples.append(SessionHealth.footprintMB())
                    print("BELLEK ara \(pooled ? "havuzlu" : "havuzsuz") \(i + 1): \(samples.last!) MB")
                }
            }
            return samples
        }.value
    }

    func testLongProbe() async throws {
        guard ProcessInfo.processInfo.environment["COUCHSUBS_MEMORY_PROBE"] != nil else { throw XCTSkip("uzun bellek ölçümü kapalı") }
        let rounds = Int(ProcessInfo.processInfo.environment["COUCHSUBS_MEMORY_ROUNDS"] ?? "") ?? 600
        let plain = try await Self.measure(rounds: rounds, pooled: false)
        print("BELLEK havuzsuz (MB, her 100 turda): \(plain)")
        let pooled = try await Self.measure(rounds: rounds, pooled: true)
        print("BELLEK havuzlu (MB, her 100 turda): \(pooled)")
    }
}
