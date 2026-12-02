// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// "Ekranı Karart" (#1584): çeviri sürerken cihazın ekranı açık kalır ama siyaha döner. iOS ve Android ekran kapanınca
/// uygulamayı durdurur, konsol bağlantısı kopar; karartılmış ekranda çeviri, TV'ye gönderim ve ses aynen sürer, pil ve
/// ısı azalır, karanlık odada ışık yapmaz. Telefonda parlaklık en aza iner (önceki değer saklanır, açılınca geri gelir);
/// masaüstünde CouchSubs'ın bulunduğu ekranı siyah bir pencere örter (donanım parlaklığı değişmez).
///
/// Bu tür yalnız durumu tutar; ekranı platform karartır. Karartma yalnız çeviri sürerken olur. Ekran dokununca (tıklama,
/// tuş), çeviri durunca ya da uygulama arka plana geçince açılır. "Çeviri Başlayınca Ekranı Karart" açıksa oturumda
/// görüntü ilk geldiğinde bir kez kendiliğinden kararır; kullanıcı açtıysa yeniden bağlanmada tekrar kararmaz.
/// Windows `ScreenDimmer.cs` ve Android `ScreenDimmer.kt` aynı kural ve aynı günlük satırları.
public struct ScreenDimmer: Equatable, Sendable {
    /// Ekranın neden açıldığı (günlük satırında yazar).
    public enum WakeReason: String, Sendable {
        case touch
        case translationStopped
        case background

        /// Günlükteki Türkçe adı.
        public var logName: String {
            switch self {
            case .touch: "dokunuldu"
            case .translationStopped: "çeviri durdu"
            case .background: "uygulama arka plana geçti"
            }
        }
    }

    /// Ekran açıldı: varsa geri yüklenecek parlaklık ve günlük satırı.
    public struct Wake: Equatable, Sendable {
        /// Karartmadan önceki parlaklık (masaüstünde ve okunamadıysa nil: değiştirilmez).
        public let brightness: Double?
        public let reason: WakeReason

        public var logLine: String { "ekran açıldı (\(reason.logName))" }
    }

    /// "Dokununca açılır" yazısının yeri (ekranın payı olarak, 0…1). OLED'de aynı yer hep yanmasın diye her karartmada değişir.
    public struct HintSpot: Equatable, Sendable {
        public let x: Double
        public let y: Double
    }

    /// Telefonda karartılınca parlaklık (iPhone `UIScreen.brightness` en düşüğü; Android pencere parlaklığı 0,01).
    public static let dimmedBrightness = 0.0
    /// "Dokununca açılır" yazısı bu kadar saniye görünür, sonra solar.
    public static let hintSeconds = 4.0
    /// Yazının sırayla dolaştığı yerler (ortadan kenarlara, kenara değmeden).
    public static let hintSpots: [HintSpot] = [
        HintSpot(x: 0.5, y: 0.5), HintSpot(x: 0.3, y: 0.3), HintSpot(x: 0.7, y: 0.7),
        HintSpot(x: 0.7, y: 0.3), HintSpot(x: 0.3, y: 0.7), HintSpot(x: 0.5, y: 0.2), HintSpot(x: 0.5, y: 0.8),
    ]

    public private(set) var isDimmed = false
    /// Karartmadan önceki parlaklık; açılınca geri yüklenir.
    public private(set) var savedBrightness: Double?
    /// Bu oturumda kaç kez karartıldı ("Dokununca açılır" yazısının yeri buna göre seçilir).
    public private(set) var count = 0
    /// Bu oturumda kendiliğinden karartma yapıldı mı (yeniden bağlanmada tekrar kararmasın).
    private var autoDimmed = false

    public init() {}

    /// "Ekranı Karart" düğmesi. Çeviri sürmüyorsa ya da ekran zaten kararmışsa bir şey olmaz (false).
    /// `brightness`: şu anki parlaklık (masaüstünde nil).
    public mutating func dim(brightness: Double?, translating: Bool) -> Bool {
        guard translating, !isDimmed else { return false }
        isDimmed = true
        savedBrightness = brightness
        count += 1
        return true
    }

    /// Görüntü geldi (konsol bağlandı). "Çeviri Başlayınca Ekranı Karart" açıksa oturumda yalnız ilk seferde karartır.
    public mutating func streamingStarted(autoDim: Bool, brightness: Double?) -> Bool {
        guard autoDim, !autoDimmed else { return false }
        autoDimmed = true
        return dim(brightness: brightness, translating: true)
    }

    /// Ekran açılır. Kararmamışsa nil. Çeviri durunca kendiliğinden karartma da sıfırlanır (sonraki oturumda yine kararır).
    public mutating func wake(_ reason: WakeReason) -> Wake? {
        if reason == .translationStopped { autoDimmed = false }
        guard isDimmed else { return nil }
        isDimmed = false
        let brightness = savedBrightness
        savedBrightness = nil
        return Wake(brightness: brightness, reason: reason)
    }

    /// Bu karartmada "Dokununca açılır" yazısının yeri.
    public var hintSpot: HintSpot { Self.hintSpots[max(0, count - 1) % Self.hintSpots.count] }

    /// Günlük satırı: "ekran karartıldı (elle)" ya da "ekran karartıldı (çeviri başlayınca)".
    public static func dimmedLine(automatic: Bool) -> String {
        "ekran karartıldı (\(automatic ? "çeviri başlayınca" : "elle"))"
    }

    /// Telefonda karartma yalnız altyazı bu telefonun ekranında gösterilmiyorsa anlamlı (yoksa altyazı da kararır).
    public static func allowedOnPhone(showsSubtitlesOnPhone: Bool) -> Bool { !showsSubtitlesOnPhone }
}
