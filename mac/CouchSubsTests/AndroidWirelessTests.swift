// SPDX-License-Identifier: AGPL-3.0-only

import CouchSubsCore
import XCTest
@testable import CouchSubs

/// Android 11+ kablosuz hata ayıklama formu (#1433): Windows'taki AndroidWirelessTests ile aynı kural; yardımcının hata
/// kodları ve hatırladığı port.
@MainActor
final class AndroidWirelessTests: XCTestCase {
    override func setUp() {
        super.setUp()
        TVInstallLog.testFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("CouchSubsTests-\(UUID().uuidString)/tvinstall.log")
    }

    override func tearDown() {
        if let file = TVInstallLog.testFile { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        TVInstallLog.testFile = nil
        super.tearDown()
    }

    func testAddressWithoutPortIsLookedUpOnTheNetwork() {
        // İlk gerçek kullanıcı (TCL, #1433) yalnız IP yazdı: istek port 0 ile döner, port ağda aranır.
        XCTAssertEqual(AndroidWireless.parse(address: "192.168.1.13", pairAddress: "", code: "").request,
                       AndroidWireless(host: "192.168.1.13", port: 0))
        XCTAssertEqual(AndroidWireless.parse(address: "192,168,1,13", pairAddress: "", code: "").request?.host, "192.168.1.13")
        XCTAssertNotNil(AndroidWireless.parse(address: "", pairAddress: "", code: "").problem)
    }

    func testWirelessFormFindsThePortOrPairsAndAsksForIt() async {
        let services = FakeServices()
        services.bundled[.androidTV] = BundledTVApp(url: URL(fileURLWithPath: "/tmp/couchsubs-androidtv_0.9.129.apk"), version: "0.9.129")
        let model = AppModel(services: services, store: MemoryStore(), defaults: .isolated())
        model.tv = LGTV(name: "TCL 65C8L", host: "192.168.1.13", brand: .androidTV)

        // Yalnız IP, ağda yok, kod yok: port istenir; metin portun TV'de nerede yazdığını söyler.
        let needPort = await model.installAndroidTVWireless(address: "192.168.1.13", pairAddress: "", code: "")
        XCTAssertEqual(needPort, String(localized: AndroidWireless.needPort))
        XCTAssertTrue(services.wirelessRequests.isEmpty)

        // Ağda yok, kod var: yalnız eşlenir (kod boşa gitmez), port istenir.
        let paired = await model.installAndroidTVWireless(address: "192.168.1.13", pairAddress: "192.168.1.13:37099", code: "482913")
        XCTAssertEqual(paired, String(localized: AndroidWireless.pairedNeedPort))
        XCTAssertEqual(services.androidPairings.map(\.pairPort), [37099])
        XCTAssertEqual(services.androidPairings.map(\.code), ["482913"])
        XCTAssertTrue(services.wirelessRequests.isEmpty)

        // Eşleme olmadı: eşleme metni.
        services.pairingFails = true
        let failed = await model.installAndroidTVWireless(address: "192.168.1.13", pairAddress: "37099", code: "111111")
        XCTAssertEqual(failed, String(localized: AndroidWireless.pairingFailed))

        // mDNS portu buldu: kurulum o portla başlar.
        services.wirelessPorts = [41234]
        let installed = await model.installAndroidTVWireless(address: "192.168.1.13", pairAddress: "", code: "")
        XCTAssertNil(installed)
        XCTAssertEqual(services.wirelessRequests.last ?? nil, AndroidWireless(host: "192.168.1.13", port: 41234))
        XCTAssertEqual(model.tvApp, .upToDate("0.9.129"))
    }

    func testAlreadyPairedTvNeedsNoCode() {
        XCTAssertEqual(AndroidWireless.parse(address: " 192.168.1.13:46873 ", pairAddress: "", code: "").request,
                       AndroidWireless(host: "192.168.1.13", port: 46873))
    }

    func testCodeNeedsThePairingWindowAndSixDigits() {
        XCTAssertNil(AndroidWireless.parse(address: "192.168.1.13:46873", pairAddress: "", code: "482913").request)
        XCTAssertNil(AndroidWireless.parse(address: "192.168.1.13:46873", pairAddress: "192.168.1.13:37099", code: "4829").request)
        let request = AndroidWireless.parse(address: "192.168.1.13:46873", pairAddress: "192.168.1.13:37099", code: "482 913").request
        XCTAssertEqual(request, AndroidWireless(host: "192.168.1.13", port: 46873, pairPort: 37099, code: "482913"))
        XCTAssertEqual(request?.pairs, true)
        XCTAssertEqual(AndroidWireless.parse(address: "192.168.1.13:46873", pairAddress: "37099", code: "482913").request?.pairPort, 37099)
    }

    func testHelperErrorsOfWirelessDebugging() {
        XCTAssertEqual(TVHelper.error(code: "NotPaired"), .notPaired)
        XCTAssertEqual(TVHelper.error(code: "PairingFailed"), .pairingFailed)
        XCTAssertTrue(TVAppState.failed(.pairingFailed).showsAndroidWirelessForm)
        XCTAssertTrue(TVAppState.devModeOff.showsAndroidWirelessForm)
        XCTAssertFalse(TVAppState.failed(.foreignApp).showsAndroidWirelessForm)
    }

    func testRememberedPortIsReadFromTheHelpersFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertNil(AndroidWireless.rememberedPort(host: "192.168.1.13", keyDirectory: directory))
        try Data(#"{"192.168.1.13":46873}"#.utf8).write(to: directory.appendingPathComponent("wireless.json"))
        XCTAssertEqual(AndroidWireless.rememberedPort(host: "192.168.1.13", keyDirectory: directory), 46873)
        XCTAssertNil(AndroidWireless.rememberedPort(host: "192.168.1.14", keyDirectory: directory))
    }
}
