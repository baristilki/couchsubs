// SPDX-License-Identifier: AGPL-3.0-only

import CChiaki
@testable import RemotePlay
import XCTest

/// PS4 desteği: aramada tür ve sistem yazılımından hedef, kayıtta ve oturumda doğru hedef; PS5 kaydı değişmez (Windows
/// ConsoleKindTests, Android ConsoleKindTest ile aynı durumlar).
final class ConsoleKindTests: XCTestCase {
    /// Değerler libchiaki'nin ChiakiTarget sayılarıyla aynı.
    func testTargetsMatchChiaki() {
        XCTAssertEqual(ConsoleTarget.ps4v8, Int(CHIAKI_TARGET_PS4_8.rawValue))
        XCTAssertEqual(ConsoleTarget.ps4v9, Int(CHIAKI_TARGET_PS4_9.rawValue))
        XCTAssertEqual(ConsoleTarget.ps4v10, Int(CHIAKI_TARGET_PS4_10.rawValue))
        XCTAssertEqual(ConsoleTarget.ps5v1, Int(CHIAKI_TARGET_PS5_1.rawValue))
        XCTAssertEqual(ConsoleTarget.ps5Unknown, Int(CHIAKI_TARGET_PS5_UNKNOWN.rawValue))
    }

    /// Keşif yanıtındaki system-version'dan hedef (chiaki_discovery_host_system_version_target ile aynı eşleme).
    func testPs4TargetFollowsSystemVersion() {
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: "07020001"), ConsoleTarget.ps4v9)  // 7.02
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: "07550001"), ConsoleTarget.ps4v9)  // 7.55
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: "08000001"), ConsoleTarget.ps4v10) // 8.00
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: "08520001"), ConsoleTarget.ps4v10) // 8.52
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: "12020001"), ConsoleTarget.ps4v10) // 12.02
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: "06720001"), ConsoleTarget.ps4v8)  // 6.72
        // Sürüm yoksa ya da okunamıyorsa en yenisi; oturum sürümü PS4'le kendisi uzlaşır.
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: nil), ConsoleTarget.ps4v10)
        XCTAssertEqual(ConsoleTarget.from(kind: .ps4, systemVersion: "abc"), ConsoleTarget.ps4v10)
    }

    /// PS5 (sürümü ne olursa olsun) uygulamanın hep kullandığı hedefte kalır.
    func testPs5AlwaysUsesTheSameTarget() {
        XCTAssertEqual(ConsoleTarget.from(kind: .ps5, systemVersion: "08050001"), ConsoleTarget.ps5v1)
        XCTAssertEqual(ConsoleTarget.from(kind: .ps5, systemVersion: "10400001"), ConsoleTarget.ps5v1)
        XCTAssertEqual(ConsoleTarget.from(kind: .ps5, systemVersion: nil), ConsoleTarget.ps5v1)
    }

    func testKindComesFromTheDiscoveryProtocol() {
        XCTAssertEqual(ConsoleTarget.kind(protocolVersion: "00030010"), .ps5)
        XCTAssertEqual(ConsoleTarget.kind(protocolVersion: "00020020"), .ps4)
        XCTAssertEqual(ConsoleTarget.kind(protocolVersion: nil), .ps4)
        XCTAssertEqual(ConsoleTarget.kind(of: ConsoleTarget.ps4v9), .ps4)
        XCTAssertEqual(ConsoleTarget.kind(of: ConsoleTarget.ps5v1), .ps5)
    }

    /// Arama paketi türün kapısına ve protokol sürümüne gider (PS5 9302/00030010, PS4 987/00020020).
    func testProbeUsesEachKindsPortAndVersion() {
        XCTAssertEqual(Console.probe(.ps5).port, 9302)
        XCTAssertEqual(Console.probe(.ps5).version, "00030010")
        XCTAssertEqual(Console.probe(.ps4).port, 987)
        XCTAssertEqual(Console.probe(.ps4).version, "00020020")
    }

    /// PS4 desteğinden önceki kayıt (hedefsiz) PS5'tir; anahtarlıktaki eski JSON aynen okunur.
    func testOldRecordIsAPs5() throws {
        let old = RegisteredConsole(host: "192.168.1.20", name: "PS5-A", registKey: Data("0123abcd".utf8),
                                    morning: Data(repeating: 7, count: 16))
        let data = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("target"))
        let decoded = try JSONDecoder().decode(RegisteredConsole.self, from: data)
        XCTAssertEqual(decoded.kind, .ps5)
        XCTAssertEqual(decoded.consoleTarget, ConsoleTarget.ps5v1)
        XCTAssertEqual(ConsoleInfo(host: "h", name: "n", isAwake: true).kind, .ps5)
    }

    /// PS4 kaydı hedefini taşır; adres değişince ya da ad güncellenince hedef korunur.
    func testPs4RecordKeepsItsTarget() throws {
        let ps4 = RegisteredConsole(host: "192.168.1.30", name: "PS4-123", registKey: Data("0123abcd".utf8),
                                    morning: Data(repeating: 7, count: 16), hostId: "AABBCCDDEEFF", target: ConsoleTarget.ps4v10)
        XCTAssertEqual(ps4.kind, .ps4)
        XCTAssertEqual(ps4.withHost("192.168.1.31").target, ConsoleTarget.ps4v10)
        let moved = ConsoleInfo(host: "192.168.1.31", name: "Salon PS4", isAwake: true, hostId: "AABBCCDDEEFF",
                                target: ConsoleTarget.ps4v10)
        XCTAssertEqual(ConsoleIdentity.updated(ps4, with: moved)?.target, ConsoleTarget.ps4v10)
        XCTAssertEqual(ConsoleIdentity.changeLine(from: ps4, to: ConsoleIdentity.updated(ps4, with: moved)!),
                       "PS4 yeni adreste bulundu: 192.168.1.30 → 192.168.1.31 (host-id ile); PS4'ün adı değişmiş: PS4-123 → Salon PS4")
        let decoded = try JSONDecoder().decode(RegisteredConsole.self, from: JSONEncoder().encode(ps4))
        XCTAssertEqual(decoded, ps4)
    }

    /// Türü farklı yanıt kayıtlı konsol sayılmaz (kimliksiz eski kayıtta aynı adlı PS5 ile PS4 karışmaz).
    func testOtherKindIsNotTheRegisteredConsole() {
        let ps5 = RegisteredConsole(host: "192.168.1.20", name: "Salon", registKey: Data(), morning: Data())
        let ps4Reply = ConsoleInfo(host: "192.168.1.20", name: "Salon", isAwake: true, target: ConsoleTarget.ps4v10)
        let ps5Reply = ConsoleInfo(host: "192.168.1.20", name: "Salon", isAwake: true, target: ConsoleTarget.ps5v1)
        XCTAssertFalse(ConsoleIdentity.isRegistered(ps4Reply, ps5))
        XCTAssertTrue(ConsoleIdentity.isRegistered(ps5Reply, ps5))
        XCTAssertEqual(ConsoleIdentity.pickMoved([ps4Reply, ps5Reply], ps5), ps5Reply)
    }

    /// Kayıt sonucu istenen hedefi kayda yazar: PS4 7.x, PS4 8.x+ ve PS5 (varsayılan).
    func testRegistrationResultCarriesTheTarget() {
        var host = ChiakiRegisteredHost()
        RemotePlay.copy(Data("PS4-123".utf8), into: &host.server_nickname)
        RemotePlay.copy(Data("0123abcd".utf8), into: &host.rp_regist_key)
        RemotePlay.copy(Data(repeating: 7, count: 16), into: &host.rp_key)
        for target in [ConsoleTarget.ps4v9, ConsoleTarget.ps4v10, ConsoleTarget.ps5v1] {
            guard case .success(let console) = Registration.result(type: CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS, host: host,
                                                                   reason: nil, errors: [], target: target) else {
                return XCTFail("Başarı bekleniyordu")
            }
            XCTAssertEqual(console.target, target)
        }
        guard case .success(let ps5) = Registration.result(type: CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS, host: host,
                                                           reason: nil, errors: []) else { return XCTFail("Başarı bekleniyordu") }
        XCTAssertEqual(ps5.kind, .ps5)
    }

    /// Kayıtlı konsol yalnız kendi türüyle aranır: PS5 kaydının ağa gönderdiği paket değişmez.
    func testFinderSearchesOnlyTheRegisteredKind() {
        let ps4 = RegisteredConsole(host: "192.168.1.30", name: "PS4-123", registKey: Data(), morning: Data(),
                                    hostId: "AABBCCDDEEFF", target: ConsoleTarget.ps4v9)
        let other = ConsoleInfo(host: "192.168.1.30", name: "PS4-123", isAwake: true, target: ConsoleTarget.ps5v1)
        let mine = ConsoleInfo(host: "192.168.1.30", name: "PS4-123", isAwake: true, hostId: "AABBCCDDEEFF",
                               target: ConsoleTarget.ps4v10)
        XCTAssertNil(ConsoleFinder(console: ps4) { _ in [other] }.locate(sweep: false).info)
        XCTAssertEqual(ConsoleFinder(console: ps4) { _ in [mine] }.locate(sweep: false).info, mine)
    }

    /// Durum metinleri kayıtlı konsolun adıyla: PS4'te ad ve Türkçe ekleri uyarlanır, PS5'te metin değişmez (#1648).
    func testStatusTextsNameTheRegisteredKind() {
        let text = "PS5'e bağlanılıyor… PS5'in açık olduğundan emin ol, PS5'i yeniden başlat; PS5'teki ayar."
        XCTAssertEqual(ConsoleKind.ps5.named(text), text)
        XCTAssertEqual(ConsoleKind.ps4.named(text),
                       "PS4'e bağlanılıyor… PS4'ün açık olduğundan emin ol, PS4'ü yeniden başlat; PS4'teki ayar.")
        XCTAssertEqual(ConsoleKind.ps4.named("Can't reach the PS5. It will reconnect when the PS5 is back."),
                       "Can't reach the PS4. It will reconnect when the PS4 is back.")
        XCTAssertEqual(ConsoleKind.ps4.named("PS5'e ulaşılamıyor. PS5 ağa dönünce kendiliğinden bağlanacak."),
                       "PS4'e ulaşılamıyor. PS4 ağa dönünce kendiliğinden bağlanacak.")
    }
}
