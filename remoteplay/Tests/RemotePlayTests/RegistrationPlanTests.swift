// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import RemotePlay

/// Elle yazılan adreste konsol türü bilinmiyorken kayıt araması (#1672, CS-2FDD9Z). Android `RegistrationPlanTest`,
/// Windows `RegistrationPlanTests` ile aynı durumlar.
final class RegistrationPlanTests: XCTestCase {
    private let host = "192.168.1.40"
    private typealias Failure = Registration.RegistrationError

    /// Sahte konsol: yalnız `answers` adımında kaydı kabul eder, gerisinde arama yanıtsız kalır.
    private final class FakeConsole: @unchecked Sendable {
        var tried: [SearchStep] = []
        let answers: (SearchStep) -> Bool
        init(answers: @escaping (SearchStep) -> Bool) { self.answers = answers }

        func once(_ step: SearchStep) throws -> RegisteredConsole {
            tried.append(step)
            guard answers(step) else {
                throw Registration.RegistrationError(.noAnswer, detail: "Regist timed out waiting for search response")
            }
            return RegisteredConsole(host: "192.168.1.40", name: "PS4-106", registKey: Data(count: 16), morning: Data(count: 16),
                                     target: step.target)
        }
    }

    func testUnknownKindTriesBothKindsInTurn() {
        XCTAssertEqual(Registration.searchSteps(target: nil, host: host), [
            SearchStep(target: ConsoleTarget.ps5v1, mode: .direct), SearchStep(target: ConsoleTarget.ps4v10, mode: .direct),
            SearchStep(target: ConsoleTarget.ps5v1, mode: .direct), SearchStep(target: ConsoleTarget.ps4v10, mode: .open),
            SearchStep(target: ConsoleTarget.ps5v1, mode: .direct), SearchStep(target: ConsoleTarget.ps4v10, mode: .broadcast),
        ])
        // Tür biliniyorsa eski plan: PS5 hep doğrudan, PS4 doğrudan → bağlanmamış soket → yayın.
        XCTAssertEqual(Registration.searchSteps(target: ConsoleTarget.ps5v1, host: host).map(\.mode), [.direct, .direct, .direct])
        XCTAssertEqual(Registration.searchSteps(target: ConsoleTarget.ps4v9, host: host).map(\.mode), [.direct, .open, .broadcast])
    }

    /// Yoklamaya yanıt vermeyen, yalnız PS4 yayın yolunda yanıt veren konsol PS4 olarak kaydedilir.
    func testPs4AnsweringOnlyOnTheBroadcastPathIsRegisteredAsPs4() async throws {
        let fake = FakeConsole { $0.kind == .ps4 && $0.mode == .broadcast }
        var log: [String] = []
        let console = try await Registration.runSteps(host: host, target: nil, log: { log.append($0) }) { try fake.once($0) }
        XCTAssertEqual(console.kind, .ps4)
        XCTAssertEqual(console.target, ConsoleTarget.ps4v10)
        XCTAssertEqual(fake.tried.count, 6)
        XCTAssertTrue(log.first?.hasPrefix("Konsol türü bilinmiyor") == true)
        XCTAssertTrue(log.contains("PS4 kayıt araması ağa yayınla, 255.255.255.255 (deneme 6)"), "\(log)")
        XCTAssertTrue(log.contains("PS5 kayıt araması doğrudan (deneme 1)"), "\(log)")
    }

    /// Hiçbir yol yanıt vermezse hata türsüz: ileti "Konsol yanıt vermedi" der, "PS5" demez.
    func testNoAnswerOnAnyPathIsNeutral() async {
        let fake = FakeConsole { _ in false }
        do {
            _ = try await Registration.runSteps(host: host, target: nil) { try fake.once($0) }
            XCTFail("kayıt olmamalıydı")
        } catch let error as Failure {
            XCTAssertEqual(error.kind, .noAnswer)
            XCTAssertNil(error.console)
            XCTAssertEqual(ConsoleKind.label(error.console, "PS5 yanıt vermedi. Telefon ve PS5 aynı Wi-Fi'da mı?"),
                           "Konsol yanıt vermedi. Telefon ve konsol aynı Wi-Fi'da mı?")
        } catch {
            XCTFail("\(error)")
        }
    }

    /// Konsol PS4 aramasına yanıt verip kodu reddederse plan durur, hata PS4'ün adıyla yazılır.
    func testAnsweredFailureStopsAndNamesTheKind() async {
        let fake = FakeConsole { _ in false }
        do {
            _ = try await Registration.runSteps(host: host, target: nil) { step in
                if step.kind == .ps4 { fake.tried.append(step); throw Failure(.wrongCode) }
                return try fake.once(step)
            }
            XCTFail("kayıt olmamalıydı")
        } catch let error as Failure {
            XCTAssertEqual(error.kind, .wrongCode)
            XCTAssertEqual(error.console, .ps4)
            XCTAssertEqual(fake.tried.count, 2)
        } catch {
            XCTFail("\(error)")
        }
    }

    /// "Connection refused" türü göstermez: tür bilinmiyorken hata nötr kalır.
    func testRefusedSearchDoesNotNameAKind() async {
        do {
            _ = try await Registration.runSteps(host: host, target: nil) { _ in throw Failure(.pairingClosed) }
            XCTFail("kayıt olmamalıydı")
        } catch let error as Failure {
            XCTAssertEqual(error.kind, .pairingClosed)
            XCTAssertNil(error.console)
        } catch {
            XCTFail("\(error)")
        }
    }

    /// Elle seçilen PS5 eski davranışla aranır (yalnız PS5, üç doğrudan deneme).
    func testChosenPs5StaysOnItsOwnPath() async {
        let fake = FakeConsole { _ in false }
        do {
            _ = try await Registration.runSteps(host: host, target: ConsoleTarget.ps5v1) { try fake.once($0) }
            XCTFail("kayıt olmamalıydı")
        } catch let error as Failure {
            XCTAssertEqual(error.console, .ps5)
        } catch {
            XCTFail("\(error)")
        }
        XCTAssertEqual(fake.tried.count, 3)
        XCTAssertTrue(fake.tried.allSatisfy { $0.kind == .ps5 && $0.mode == .direct })
    }

    func testNeutralTextsNameNoConsole() {
        XCTAssertEqual(ConsoleKind.neutral("PS5'i eşle"), "Konsolu eşle")
        XCTAssertEqual(ConsoleKind.neutral("PS5'e bağlanılıyor (en çok 30 sn)…"), "Konsola bağlanılıyor (en çok 30 sn)…")
        XCTAssertEqual(ConsoleKind.neutral("PS5'te Ayarlar › Sistem açık mı; PS5'in kodu."),
                       "Konsolda Ayarlar › Sistem açık mı; konsolun kodu.")
        XCTAssertEqual(ConsoleKind.neutral("Pair your PS5"), "Pair your console")
        XCTAssertEqual(ConsoleKind.neutral("The PS5 did not respond. Are the phone and PS5 on the same Wi-Fi?"),
                       "The console did not respond. Are the phone and console on the same Wi-Fi?")
        XCTAssertEqual(ConsoleKind.neutral("Searching for the PS5 / PS4"), "Searching for the PS5 / PS4")
        XCTAssertEqual(ConsoleKind.label(.ps4, "PS5'i eşle"), "PS4'ü eşle")
        XCTAssertEqual(ConsoleKind.label(.ps5, "PS5'i eşle"), "PS5'i eşle")
    }
}
