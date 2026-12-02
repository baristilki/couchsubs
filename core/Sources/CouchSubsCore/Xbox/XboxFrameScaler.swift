// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import CoreVideo
import Foundation
import VideoToolbox

/// Xbox karesinin okuma hattına giden boyu (iPhone ve Mac). Xbox 2560×1440 yayın verir; VideoToolbox'ın iki düzlemli 420f
/// (YUV) karesi CGImage'a çevrilirken her karede 14,7 MB'lık yeni bir BGRA kopya çıkıyordu, telefon araması ve bildirim
/// kartı araması da bu büyük kareyi (ağın tam katı olmayan ölçekte) kendi çözünürlüğünde çiziyordu. iPhone 1.0.15 (#1568,
/// Xbox, GTA 6 telefon açık): bellek 5 dakikada 0,7 → 2,1 GB, sonra 3 GB, uygulama kapanıyordu; aynı sürüm PS5'te
/// (1920×1080 BGRA) 2 saat sorunsuz. Kare artık PS5 karesiyle aynı biçimde verilir: en çok 1920×1080, BGRA, BT.709,
/// kendi havuzundan (havuz dolarsa yeni arabellek alınmaz, kare atlanır; havuz kurulamazsa eski yol). Altyazı ve telefon yazısı 1080p'de PS5'teki gibi
/// okunur. Android karesi zaten önceden ayrılmış arabelleğe kopyalanır (XboxFramePipe.kt).
public final class XboxFrameScaler: @unchecked Sendable {
    /// Okuma hattına giden karenin en büyük boyu (PS5 karesi).
    public static let maxWidth = 1920
    public static let maxHeight = 1080
    /// Havuzdaki en çok arabellek: okuma hattı, telefon araması ve önizleme aynı anda birkaç kare tutabilir.
    public static let poolLimit = 6

    private let lock = NSLock()
    private var session: VTPixelTransferSession?
    private var pool: CVPixelBufferPool?
    private var poolSize: (width: Int, height: Int)?

    public init() {}

    /// Kaynağın en-boy oranını koruyan hedef boy; kaynak sınırın içindeyse kendisi. Çift sayıya yuvarlanır.
    public static func targetSize(width: Int, height: Int) -> (width: Int, height: Int) {
        guard width > maxWidth || height > maxHeight, width > 0, height > 0 else { return (width, height) }
        let scale = min(Double(maxWidth) / Double(width), Double(maxHeight) / Double(height))
        func even(_ value: Double) -> Int { max(2, Int((value / 2).rounded()) * 2) }
        return (even(Double(width) * scale), even(Double(height) * scale))
    }

    /// VideoToolbox karesinden okuma hattının CGImage'ı. Kare sınırın içindeyse ve BGRA ise doğrudan (PS5 yolu); büyükse ya
    /// da YUV ise havuzdaki BGRA arabelleğe küçültülerek çevrilir. Çevrilemezse eski yol (doğrudan CGImage).
    public func image(from buffer: CVPixelBuffer) -> CGImage? {
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let target = Self.targetSize(width: width, height: height)
        let direct = target.width == width && target.height == height
            && CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA
        guard !direct else { return Self.cgImage(buffer) }
        switch autoreleasepool(invoking: { scale(buffer, to: target) }) {
        case .scaled(let scaled): return Self.cgImage(scaled)
        // Havuz dolu: okuma hattı kareleri bırakmıyor; bu kare atlanır (yeni büyük kopya açılmaz).
        case .busy: return nil
        case .unavailable: return Self.cgImage(buffer)
        }
    }

    /// Havuzu bırakır (bellek uyarısı, oturum sonu); sonraki karede yeniden kurulur.
    public func reset() {
        lock.withLock {
            if let pool { CVPixelBufferPoolFlush(pool, .excessBuffers) }
            pool = nil
            poolSize = nil
            if let session { VTPixelTransferSessionInvalidate(session) }
            session = nil
        }
    }

    private static func cgImage(_ buffer: CVPixelBuffer) -> CGImage? {
        var image: CGImage?
        VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
        return image
    }

    private enum Scaled {
        case scaled(CVPixelBuffer)
        case busy
        case unavailable
    }

    private func scale(_ source: CVPixelBuffer, to size: (width: Int, height: Int)) -> Scaled {
        lock.withLock { () -> Scaled in
            if session == nil {
                var made: VTPixelTransferSession?
                VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &made)
                guard let made else { return .unavailable }
                // Küçültme kalitesi: yazının kenarları yumuşak kalsın (yazı tanıma ve telefon araması için).
                VTSessionSetProperty(made, key: kVTPixelTransferPropertyKey_ScalingMode, value: kVTScalingMode_Normal)
                session = made
            }
            if pool == nil || poolSize.map({ $0 != size }) ?? true {
                if let pool { CVPixelBufferPoolFlush(pool, .excessBuffers) }
                let attributes: [String: Any] = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
                    kCVPixelBufferCGImageCompatibilityKey as String: true,
                ]
                let poolAttributes: [String: Any] = [kCVPixelBufferPoolMinimumBufferCountKey as String: 2]
                var made: CVPixelBufferPool?
                CVPixelBufferPoolCreate(nil, poolAttributes as CFDictionary, attributes as CFDictionary, &made)
                guard let made else { return .unavailable }
                pool = made
                poolSize = size
            }
            guard let session, let pool else { return .unavailable }
            var out: CVPixelBuffer?
            let auxiliary = [kCVPixelBufferPoolAllocationThresholdKey as String: Self.poolLimit] as CFDictionary
            let made = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, auxiliary, &out)
            if made == kCVReturnWouldExceedAllocationThreshold { return .busy }
            guard made == kCVReturnSuccess, let out else { return .unavailable }
            // Renk ekleri (BT.709) kaynaktan: CGImage'ın renk uzayı PS5 karesininkiyle aynı olur.
            CVBufferPropagateAttachments(source, out)
            guard VTPixelTransferSessionTransferImage(session, from: source, to: out) == noErr else { return .unavailable }
            return .scaled(out)
        }
    }
}
