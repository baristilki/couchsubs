// SPDX-License-Identifier: AGPL-3.0-only

import SwiftUI

extension TVAppState {
    /// Android TV'de kablosuz hata ayıklama formunun (#1433) görüneceği durumlar: hata ayıklama kapalı görünürken ya da
    /// bağlantı/eşleme hatasında. Windows TvAppCard.ShowsWirelessFor ile aynı.
    var showsAndroidWirelessForm: Bool {
        switch self {
        case .devModeOff: true
        case .failed(let error, _): [.unreachable, .notPaired, .pairingFailed, .tvNotResponding].contains(error)
        default: false
        }
    }
}

/// "Eşleştirme kodu ile bağlan (Android 11 ve sonrası)": yeni Android TV / Google TV'lerde 5555 kapalıdır; TV'de Kablosuz
/// hata ayıklama'daki IP adresi ve port, ilk kurulumda eşleme penceresinin adresi ve 6 haneli kod yazılır (#1433). Bir kez
/// eşlenen TV'de kod boş bırakılır. Windows TvAppCard'daki WirelessSteps ve telefonlardaki "Kablosuz hata ayıklama"
/// sekmesiyle aynı alanlar ve metinler.
struct AndroidWirelessForm: View {
    @EnvironmentObject private var model: AppModel
    @State private var address = ""
    @State private var pairAddress = ""
    @State private var code = ""
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space("s")) {
            Text("Connect with a pairing code (Android 11 and later)").font(.dsBodyStrong).foregroundStyle(Color.dsText)
            Text("Newer Android TV and Google TV models keep the USB/network debugging port closed and use Wireless debugging instead.")
                .dsMuted().fixedSize(horizontal: false, vertical: true)
            Text("1. On the TV, open Settings › Developer options › Wireless debugging and turn it on. Type the “IP address & Port” at the top of that screen below. If you type only the IP address, CouchSubs looks up the port itself.")
                .font(.dsSmall).foregroundStyle(Color.dsText).fixedSize(horizontal: false, vertical: true)
            Text("2. The first time, press “Pair device with pairing code” on the TV. Type the “IP address & Port” and the “Wi-Fi pairing code” from that window (its port is different from the one above), then press Pair and install while the window is still open.")
                .font(.dsSmall).foregroundStyle(Color.dsText).fixedSize(horizontal: false, vertical: true)
            DSUnit(title: "“IP address & Port” on the TV's Wireless debugging screen (e.g. 192.168.1.13:41234)") {
                DSFieldChrome(mono: true) { TextField(text: $address) { Text(verbatim: "192.168.1.13:41234") }.textFieldStyle(.plain) }
            }
            DSUnit(title: "“IP address & Port” in the “Pair device with pairing code” window (e.g. 192.168.1.13:37099)") {
                DSFieldChrome(mono: true) { TextField(text: $pairAddress) { Text(verbatim: "192.168.1.13:37099") }.textFieldStyle(.plain) }
            }
            DSUnit(title: "“Wi-Fi pairing code” (6 digits; leave empty if already paired)") {
                DSFieldChrome(mono: true) {
                    TextField(text: $code) { Text(verbatim: "123456") }.textFieldStyle(.plain)
                        .onChange(of: code) { value in
                            let digits = String(value.filter { $0.isASCII && $0.isNumber }.prefix(6))
                            if digits != value { code = digits }
                        }
                }
            }
            if let problem {
                Text(verbatim: problem).font(.dsSmall).foregroundStyle(Color.dsLive).fixedSize(horizontal: false, vertical: true)
            }
            Button("Pair and install") { Task { await install() } }
                .buttonStyle(DSButtonStyle(kind: .primary, busy: busy))
                .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            // Adres alanı TV'nin adresiyle dolar; port yazılmazsa ağda aranır (#1433).
            if address.isEmpty, let host = model.tv?.host, !host.isEmpty { address = host }
        }
    }

    private func install() async {
        busy = true
        defer { busy = false }
        problem = await model.installAndroidTVWireless(address: address, pairAddress: pairAddress, code: code)
        // Kod tek kullanımlık: eşleşme yapıldıysa (port eksik olsa da) silinir.
        if problem == nil || problem == String(localized: AndroidWireless.pairedNeedPort) { code = "" }
    }
}
