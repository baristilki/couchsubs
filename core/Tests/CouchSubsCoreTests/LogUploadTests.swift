// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import CouchSubsCore

/// "Günlüğü gönder": gzip gövde, istek ve sunucu yanıtları (Fixtures/log-upload.json; Windows LogUploadTests.cs ve Android
/// LogUploadTest.kt aynı dosyayı okur). Ağ yok: gönderim sahte bir taşıyıcıyla denenir.
final class LogUploadTests: XCTestCase {
    private struct Case: Decodable { let status: Int; let body: String; let expected: String }

    private func label(_ outcome: LogUpload.Outcome) -> String {
        switch outcome {
        case .sent(let code): return "sent:\(code)"
        case .rateLimited: return "rate_limited"
        case .tooLarge: return "too_large"
        case .failed: return "failed"
        }
    }

    func testSharedResponseCases() throws {
        let url = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("log-upload.json")
        let cases = try JSONDecoder().decode([Case].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(cases.count, 8)
        for item in cases {
            XCTAssertEqual(label(LogUpload.outcome(status: item.status, body: Data(item.body.utf8))), item.expected, "\(item.status) \(item.body)")
        }
    }

    func testCompressesToGzipThatOpensBack() throws {
        let text = "[10:00] PS5 bağlandı 192.168.1.20\n" + String(repeating: "altyazı satırı\n", count: 2000)
        let body = LogUpload.compress(text)
        XCTAssertEqual(Array(body.prefix(3)), [0x1f, 0x8b, 8])
        XCTAssertLessThan(body.count, text.utf8.count / 5)
        XCTAssertEqual(String(decoding: try Gzip.decompress(body), as: UTF8.self), text)
    }

    func testRequestIsGzipPostWithPlatform() {
        let body = LogUpload.compress("günlük")
        let request = LogUpload.request(body: body, platform: "ios", version: "1.0.15")
        XCTAssertEqual(request.url, LogUpload.defaultEndpoint)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/gzip")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-CouchSubs-Platform"), "ios")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-CouchSubs-Version"), "1.0.15")
        XCTAssertEqual(request.httpBody, body)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testSendUsesTransportAndMapsResult() async {
        let sent = await LogUpload.send(text: "günlük", platform: "mac", version: "1.0") { request in
            XCTAssertEqual(request.httpBody.map { Array($0.prefix(2)) }, [0x1f, 0x8b])
            let response = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"code":"CS-7F3K9Q"}"#.utf8), response)
        }
        XCTAssertEqual(sent, .sent(code: "CS-7F3K9Q"))
        let offline = await LogUpload.send(text: "günlük", platform: "mac", version: "1.0") { _ in throw URLError(.notConnectedToInternet) }
        XCTAssertEqual(offline, .failed)
    }
}
