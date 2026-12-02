// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// "Günlüğü gönder" (masaüstünde Günlüğü Kopyala'nın yanında, telefonda Profil › Hakkında): maskelenmiş günlük metni
/// (LogShare) gzip'lenip CouchSubs günlük sunucusuna (server/logs) gönderilir; sunucu kısa bir kod döner (CS-7F3K9Q).
/// Kullanıcı kodu X'te ya da GitHub'da yazar, günlük kodla indirilir. Günlük 30 gün sonra silinir. Kimlik, IP ya da hesap
/// bilgisi gönderilmez; yalnız platform ve sürüm başlıkta gider. Windows CouchSubs.Core/LogUpload.cs ve Android
/// core/LogUpload.kt ile aynı kurallar; yanıtlar ortak deneme dosyası log-upload.json ile sınanır.
public enum LogUpload {
    /// Sunucu adresi (havuzun yanında, aynı Cloudflare hesabı); denemede `COUCHSUBS_LOGS_URL` ile değişir.
    public static let defaultEndpoint = URL(string: "https://couchsubs-logs.enmera.workers.dev/v1/logs")!
    /// Sunucunun kabul ettiği en büyük sıkıştırılmış gövde.
    public static let maxBytes = 5 * 1024 * 1024
    /// Kodun biçimi: "CS-" ve karışmayan alfabeden 6 karakter.
    public static let codePattern = #"^CS-[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$"#

    public enum Outcome: Equatable, Sendable {
        case sent(code: String)
        /// IP başına saatlik sınır (429).
        case rateLimited
        /// Sıkıştırılmış günlük 5 MB'tan büyük (413 ya da gönderilmeden).
        case tooLarge
        /// Ağ hatası, sunucu hatası ya da anlaşılmayan yanıt.
        case failed
    }

    public typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public static var endpoint: URL {
        if let value = ProcessInfo.processInfo.environment["COUCHSUBS_LOGS_URL"], let url = URL(string: value), url.scheme != nil {
            return url
        }
        return defaultEndpoint
    }

    /// RFC 1952 gzip.
    public static func compress(_ text: String) -> Data {
        Data(Gzip.compress([UInt8](text.utf8)))
    }

    /// Gönderilecek istek: POST, `application/gzip`, platform ("mac", "ios") ve sürüm başlıkta.
    public static func request(body: Data, platform: String, version: String, url: URL = endpoint) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/gzip", forHTTPHeaderField: "Content-Type")
        request.setValue(platform, forHTTPHeaderField: "X-CouchSubs-Platform")
        request.setValue(version, forHTTPHeaderField: "X-CouchSubs-Version")
        return request
    }

    /// Sunucunun yanıtı: 201 ve geçerli kod → gönderildi; 429 → sınır; 413 → büyük; gerisi hata.
    public static func outcome(status: Int, body: Data) -> Outcome {
        switch status {
        case 200...299:
            guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let code = object["code"] as? String,
                  code.range(of: codePattern, options: .regularExpression) != nil else { return .failed }
            return .sent(code: code)
        case 429: return .rateLimited
        case 413: return .tooLarge
        default: return .failed
        }
    }

    /// Metni (zaten maskelenmiş) sıkıştırıp gönderir.
    public static func send(text: String, platform: String, version: String, url: URL = endpoint,
                            transport: Send = { try await URLSession.shared.data(for: $0) }) async -> Outcome {
        let body = compress(text)
        guard body.count <= maxBytes else { return .tooLarge }
        do {
            let (data, response) = try await transport(request(body: body, platform: platform, version: version, url: url))
            guard let http = response as? HTTPURLResponse else { return .failed }
            return outcome(status: http.statusCode, body: data)
        } catch {
            return .failed
        }
    }
}
