// SPDX-License-Identifier: AGPL-3.0-only

import CoreGraphics
import Foundation

/// Görüntü bir pencereden (PS Remote Play, chiaki-ng, seçilen oyun/OBS penceresi) okunurken yerinde çevrilen öğelerin
/// (telefon balonları, harita kartı, ek alanlar) o pencerenin üstünde, kendi yerlerinde çizilmesi (#1479, #1616). Saydam
/// altyazı penceresi kullanıcının seçtiği sabit alandır; telefon ona sığdırılınca yazı küçülüyor, balonların yanına
/// düşüyordu. Yalnız bilgisayarda: telefonlarda görüntü uygulamanın içindedir, öğeler zaten kendi yerinde çizilir.
/// Windows'ta aynı kurallar `GameWindowPlacement` (CouchSubs.Shell).
///
/// ScreenCaptureKit pencerenin tamamını (başlık çubuğuyla) pencere oranında okur; karedeki 0…1 koordinat pencerenin
/// ekrandaki çerçevesine (nokta) oranlanır. Retina ölçeği kareyi büyütür, oranı değiştirmez. Pencere boyu değişip okuma
/// yeni boya henüz geçmediyse oranlar uymaz: katman o an çizilmez, öğeler eskisi gibi altyazı penceresinde kalır.
public enum GameWindowPlacement {
    /// Okunan karenin oranı ile pencerenin oranı arasındaki en büyük göreli fark.
    public static let shapeTolerance: CGFloat = 0.02
    /// Yerinde çeviri katmanının yeri ne sıklıkla yoklanır (saniyede en çok 10).
    public static let trackInterval: TimeInterval = 0.1

    /// Katman bu oturumda kullanılır mı: ayar açık, altyazı bilgisayar ekranında (saydam pencere) ve görüntü bir pencereden
    /// okunuyor.
    public static func applies(enabled: Bool, showsOnComputer: Bool, readsWindow: Bool) -> Bool {
        enabled && showsOnComputer && readsWindow
    }

    /// Okunan kare (`captured`, okumanın kurulduğu pencere boyu) ile pencerenin şimdiki boyu aynı oranda mı.
    public static func sameShape(_ captured: CGSize, _ window: CGSize) -> Bool {
        guard captured.width > 0, captured.height > 0, window.width > 0, window.height > 0 else { return false }
        let frame = captured.width / captured.height
        return abs(frame - window.width / window.height) / frame <= shapeTolerance
    }

    /// Pencerenin Core Graphics çerçevesi (ana ekranın sol üstü başlangıç, aşağı doğru artar) AppKit çerçevesine (ana
    /// ekranın sol altı başlangıç, yukarı doğru artar). Ana ekranın yüksekliği bütün ekranlar için aynı dönüşümü verir.
    public static func appKitFrame(_ bounds: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: bounds.minX, y: primaryScreenHeight - bounds.maxY, width: bounds.width, height: bounds.height)
    }

    /// Katmanın yeri: pencere ekranda ve okunan kare onun oranındaysa pencerenin AppKit çerçevesi; değilse nil (katman gizli,
    /// öğeler altyazı penceresinde).
    public static func area(window bounds: CGRect?, onScreen: Bool, captured: CGSize?, primaryScreenHeight: CGFloat) -> CGRect? {
        guard onScreen, let bounds, let captured, bounds.width >= 2, bounds.height >= 2,
              sameShape(captured, bounds.size) else { return nil }
        return appKitFrame(bounds, primaryScreenHeight: primaryScreenHeight)
    }

    /// Karedeki oranlı nokta (0…1, sol üst başlangıç) pencerenin Core Graphics çerçevesinde hangi nokta.
    public static func screenPoint(x: Double, y: Double, in bounds: CGRect) -> CGPoint {
        CGPoint(x: bounds.minX + CGFloat(x) * bounds.width, y: bounds.minY + CGFloat(y) * bounds.height)
    }

    /// Karedeki oranlı kutunun pencerenin Core Graphics çerçevesindeki yeri (nokta).
    public static func screenRect(_ box: TextBox, in bounds: CGRect) -> CGRect {
        let a = screenPoint(x: box.left, y: box.top, in: bounds)
        let b = screenPoint(x: box.right, y: box.bottom, in: bounds)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    /// Karedeki piksel (Retina karesinde `scale` kat büyük) pencerenin Core Graphics çerçevesinde hangi nokta.
    public static func screenPoint(pixel: CGPoint, frame: CGSize, in bounds: CGRect) -> CGPoint {
        guard frame.width > 0, frame.height > 0 else { return bounds.origin }
        return screenPoint(x: Double(pixel.x / frame.width), y: Double(pixel.y / frame.height), in: bounds)
    }
}
