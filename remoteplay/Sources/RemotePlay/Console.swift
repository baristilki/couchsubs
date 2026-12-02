// SPDX-License-Identifier: AGPL-3.0-only

import CChiaki
import Darwin
import Foundation

public struct ConsoleInfo: Codable, Hashable, Sendable {
    public let host: String
    public let name: String
    public let isAwake: Bool
    /// PS5'te o an çalışan uygulama (keşif yanıtındaki `running-app-titleid` ve `running-app-name`); ana ekranda ya
    /// da dinlenme modunda yok.
    public let runningAppTitleId: String?
    public let runningAppName: String?
    /// PS5'in değişmeyen kimliği (keşif yanıtındaki `host-id`: PS5'in MAC adresi, 12 onaltılık hane; bkz.
    /// `ConsoleIdentity.normalized`). Adı ve adresi değişse de aynı kalır; yanıtta yoksa nil.
    public let hostId: String?
    /// libchiaki hedefi (`ConsoleTarget`): türü (PS5/PS4) ve PS4'ün sistem yazılımına göre protokol sürümü. Yoksa PS5
    /// (yalnız PS5 aranırken yazılmış kayıtlar ve testler).
    public let target: Int?

    public init(host: String, name: String, isAwake: Bool, runningAppTitleId: String? = nil, runningAppName: String? = nil,
                hostId: String? = nil, target: Int? = nil) {
        self.host = host
        self.name = name
        self.isAwake = isAwake
        self.runningAppTitleId = runningAppTitleId
        self.runningAppName = runningAppName
        self.hostId = ConsoleIdentity.normalized(hostId)
        self.target = target
    }

    /// Konsolun türü (hedef bilinmiyorsa PS5).
    public var kind: ConsoleKind { ConsoleTarget.kind(of: target ?? ConsoleTarget.ps5v1) }
}

/// Yerel ağdaki PS5 ve PS4'leri bulur ve uyutulmuş olanı uyandırır.
public enum Console {
    /// `host` verilirse yalnız o adrese sorulur (genel yayın bazı ağlarda engellenebiliyor). `kinds`: aranan türler
    /// (kurulumda ikisi; kayıtlı konsol yalnız kendi türüyle aranır).
    public static func discover(timeout: Duration = .seconds(3), host: String? = nil,
                                kinds: [ConsoleKind] = ConsoleKind.all) async -> [ConsoleInfo] {
        // Arama birkaç saniye uyuyarak bekler; Swift'in iş havuzunu tutmamak için ayrı kuyrukta çalışır.
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: search(timeout: timeout, host: host, kinds: kinds))
            }
        }
    }

    /// Kayıtlı konsolu (PS5 ya da PS4) dinlenme modundan uyandırır.
    public static func wake(_ console: RegisteredConsole) throws {
        guard let credential = console.wakeCredential else { throw ChiakiError(code: CHIAKI_ERR_INVALID_DATA) }
        let logger = ChiakiLogger()
        // Günlük çağrı bitene dek yaşamalı: Swift onu son kullanımda (`pointer` okununca) bırakabilir, libchiaki ise
        // uyandırma sırasında günlüğe yazar (serbest kalmış belleğe yazmak chiaki_log'da çökertir).
        let error = withExtendedLifetime(logger) {
            chiaki_discovery_wakeup(logger.pointer, nil, console.host, credential, console.kind == .ps5)
        }
        guard error.isSuccess else { throw ChiakiError(code: error) }
    }

    private final class Collector {
        var hosts: [String: ConsoleInfo] = [:]
        var kinds: Set<ConsoleKind> = [.ps5]
        let lock = NSLock()
    }

    /// Aramada her adrese ayrı paket gider (ağ başına ~1000 adres, yarım saniyede bir); boştaki adreslere gönderim
    /// "Discovery failed to send: Host is down" gibi hatayla döner ve her biri günlüğe yazılınca remoteplay.log saniyede
    /// yüzlerce satır büyüyordu. Aynı gönderim hatası bir aramada yalnız ilk kez yazılır, kaç kez tekrarlandığı arama
    /// sonunda tek satırda söylenir. Başka satırlara (ve başka gönderim hatalarına) dokunulmaz.
    final class SendErrorDigest {
        static let prefix = "Discovery failed to send"
        private let lock = NSLock()
        private var counts: [String: Int] = [:]
        private var order: [String] = []

        /// Satır günlüğe yazılsın mı: gönderim hatası değilse ya da bu aramada ilk kez görülüyorsa evet.
        func admit(_ text: String) -> Bool {
            guard text.hasPrefix(Self.prefix) else { return true }
            lock.lock()
            defer { lock.unlock() }
            let count = (counts[text] ?? 0) + 1
            counts[text] = count
            if count == 1 { order.append(text) }
            return count == 1
        }

        /// Tekrarlanan hataların özeti (ilk kez yazılan satır dışında kaç kez daha geldiği); tekrar yoksa boş.
        func summary(targets: Int) -> [String] {
            lock.lock()
            defer { lock.unlock() }
            return order.compactMap { text in
                guard let count = counts[text], count > 1 else { return nil }
                return "[chiaki error] \(text) (bu PS5 aramasında toplam \(count) kez, \(targets) adrese soruldu)"
            }
        }
    }

    /// Arama paketi: türün kapısı (PS5 9302, PS4 987) ve protokol sürümü.
    static func probe(_ kind: ConsoleKind) -> (port: UInt16, version: String) {
        switch kind {
        case .ps5: return (UInt16(CHIAKI_DISCOVERY_PORT_PS5), CHIAKI_DISCOVERY_PROTOCOL_VERSION_PS5)
        case .ps4: return (UInt16(CHIAKI_DISCOVERY_PORT_PS4), CHIAKI_DISCOVERY_PROTOCOL_VERSION_PS4)
        }
    }

    static func search(timeout: Duration, host: String?, kinds: [ConsoleKind] = ConsoleKind.all) -> [ConsoleInfo] {
        let logger = ChiakiLogger()
        let sendErrors = SendErrorDigest()
        logger.shouldWrite = { sendErrors.admit($0) }
        // İlk defer en son çalışır: günlük, aşağıdaki chiaki_discovery_fini de dahil her C çağrısından sonra bırakılır.
        defer { withExtendedLifetime(logger) {} }
        let discovery = UnsafeMutablePointer<ChiakiDiscovery>.allocate(capacity: 1)
        let thread = UnsafeMutablePointer<ChiakiDiscoveryThread>.allocate(capacity: 1)
        defer {
            discovery.deallocate()
            thread.deallocate()
        }
        guard chiaki_discovery_init(discovery, logger.pointer, sa_family_t(AF_INET)).isSuccess else { return [] }
        defer { chiaki_discovery_fini(discovery) }

        let collector = Collector()
        collector.kinds = Set(kinds)
        let user = Unmanaged.passUnretained(collector).toOpaque()
        guard chiaki_discovery_thread_start(thread, discovery, { host, user in
            guard let host, let user, let address = host.pointee.host_addr else { return }
            let collector = Unmanaged<Collector>.fromOpaque(user).takeUnretainedValue()
            let kind = ConsoleTarget.kind(protocolVersion: host.pointee.device_discovery_protocol_version.map { String(cString: $0) })
            guard collector.kinds.contains(kind) else { return }
            let target = ConsoleTarget.from(kind: kind, systemVersion: host.pointee.system_version.map { String(cString: $0) })
            let info = ConsoleInfo(host: String(cString: address),
                                   name: host.pointee.host_name.map { String(cString: $0) } ?? kind.displayName,
                                   isAwake: host.pointee.state == CHIAKI_DISCOVERY_HOST_STATE_READY,
                                   runningAppTitleId: host.pointee.running_app_titleid.map { String(cString: $0) },
                                   runningAppName: host.pointee.running_app_name.map { String(cString: $0) },
                                   hostId: host.pointee.host_id.map { String(cString: $0) },
                                   target: target)
            collector.lock.lock()
            collector.hosts[info.host] = info
            collector.lock.unlock()
        }, user).isSuccess else { return [] }

        // Her tür için ayrı paket (kapı ve protokol sürümü farklı). Kayıtlı PS5 aranırken yalnız PS5 paketi gider.
        let probes = kinds.map { kind -> (port: UInt16, version: UnsafeMutablePointer<CChar>) in
            let probe = probe(kind)
            return (probe.port, strdup(probe.version)!)
        }
        defer { for probe in probes { free(probe.version) } }

        // Adres verilmezse yerel ağdaki her adrese ayrı ayrı sorulur; macOS'ta genel yayına PS5'ten
        // yanıt gelmeyebiliyor, tek tek sorgu her ağda çalışıyor.
        let targets: [in_addr_t] = host.map { [inet_addr($0)] } ?? localSubnetAddresses()

        // Yanıt kaçmasın diye arama birkaç kez tekrarlanır; ağ taraması seyreltilir (bkz. `SweepPacing`).
        let end = ContinuousClock.now + timeout
        let sweep = SweepPacing.isSweep(targets.count)
        var round = 0
        var sent = 0
        while ContinuousClock.now < end {
            for target in SweepPacing.sendsInRound(round, targetCount: targets.count) ? targets : [] {
                if sweep && ContinuousClock.now >= end { break }
                for probe in probes {
                    var packet = ChiakiDiscoveryPacket(cmd: CHIAKI_DISCOVERY_CMD_SRCH, protocol_version: probe.version,
                                                       user_credential: 0)
                    var address = sockaddr_in()
                    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                    address.sin_family = sa_family_t(AF_INET)
                    address.sin_port = in_port_t(probe.port).bigEndian
                    address.sin_addr.s_addr = target
                    withUnsafeMutablePointer(to: &address) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            _ = chiaki_discovery_send(discovery, &packet, $0, MemoryLayout<sockaddr_in>.size)
                        }
                    }
                    sent += 1
                }
                if sweep { usleep(SweepPacing.paceMicroseconds) }
            }
            round += 1
            Thread.sleep(forTimeInterval: 0.5)
        }
        chiaki_discovery_thread_stop(thread)
        for line in sendErrors.summary(targets: targets.count) { RemotePlayLog.write(line) }
        NetworkLoad.shared.discovery(sweep: sweep, packets: sent)

        collector.lock.lock()
        defer { collector.lock.unlock() }
        return collector.hosts.values.sorted { $0.host < $1.host }
    }

    /// Bağlı IPv4 ağlarındaki tüm adresler (en çok /22, yani 1022 adres), her ağın yayın adresi ve genel yayın.
    static func localSubnetAddresses() -> [in_addr_t] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [INADDR_BROADCAST] }
        defer { freeifaddrs(list) }
        var networks: [(address: UInt32, netmask: UInt32)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            let flags = Int32(entry.ifa_flags)
            // iPhone'un hücresel bağdaştırıcısı (pdp_ip) ev ağında değildir; PS5 orada aranmaz.
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, !isCellular(String(cString: entry.ifa_name)),
                  entry.ifa_addr?.pointee.sa_family == sa_family_t(AF_INET), let mask = entry.ifa_netmask else { continue }
            let address = UInt32(bigEndian: entry.ifa_addr!.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr })
            let netmask = UInt32(bigEndian: mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr })
            networks.append((address, netmask))
        }
        return targets(networks: networks).map { $0.bigEndian }
    }

    static func isCellular(_ interface: String) -> Bool { interface.hasPrefix("pdp_ip") }

    /// Arama hedefleri (ana bilgisayar sıralı). Eskiden genel yayın yalnız hiç adres bulunamazsa ekleniyordu; Wi-Fi
    /// /22'den büyükken (ör. /16) başka bir arayüz (VPN, sanal makine) adres verince PS5'in ağına hiç sorulmuyordu.
    /// Artık her ağın kendi yayın adresi ve genel yayın da her zaman eklenir.
    static func targets(networks: [(address: UInt32, netmask: UInt32)]) -> [UInt32] {
        var result: [UInt32] = []
        for network in networks {
            result += hosts(address: network.address, netmask: network.netmask)
            if ~network.netmask > 1 { result.append((network.address & network.netmask) | ~network.netmask) }
        }
        result.append(UInt32(INADDR_BROADCAST))
        var seen = Set<UInt32>()
        return result.filter { seen.insert($0).inserted }
    }

    /// Ağdaki diğer adresler (ağ ve yayın adresi hariç); /22'den büyük ağlarda boş.
    static func hosts(address: UInt32, netmask: UInt32) -> [UInt32] {
        let hostCount = ~netmask
        guard hostCount > 1, hostCount <= 1023 else { return [] }
        let network = address & netmask
        return (1..<hostCount).map { network + $0 }.filter { $0 != address }
    }
}

/// Kurulumdaki konsol aramasının remoteplay.log satırı (Windows ve Android `ConsoleSearchLog` ile aynı). PS4'te kaydın hangi
/// hedefle yapılacağı da yazılır (sistem yazılımından seçilen `ConsoleTarget`).
public enum ConsoleSearchLog {
    public static func line(_ found: [ConsoleInfo]) -> String {
        "Konsol araması: " + (found.isEmpty ? "bulunamadı" : found.map { console in
            "\(console.name) \(console.host)"
                + (console.kind == .ps4 ? " (PS4, hedef \(console.target ?? ConsoleTarget.ps4v10))" : "")
                + (console.isAwake ? "" : " (dinlenmede)")
        }.joined(separator: ", "))
    }
}
