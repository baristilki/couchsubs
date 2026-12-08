// SPDX-License-Identifier: AGPL-3.0-only

import CChiaki
import Foundation

/// PS5'e (ya da PS4'e) kaydedilmiş bu cihazın bağlantı bilgileri. Anahtarlıkta saklanır.
public struct RegisteredConsole: Codable, Equatable, Sendable {
    public let host: String
    public let name: String
    /// 16 baytlık kayıt anahtarı (ASCII onaltılık, sıfırla doldurulmuş).
    public let registKey: Data
    /// 16 baytlık oturum anahtarı ("morning").
    public let morning: Data
    /// PS5'in değişmeyen kimliği (keşifteki `host-id`, yani PS5'in MAC adresi; bkz. `ConsoleIdentity`). Kayıtta PS5'in
    /// bildirdiği MAC'ten yazılır; eski kayıtlarda yoktur ve PS5 ilk kez adıyla bulunduğunda öğrenilir. PS5 yeni adreste
    /// bununla aranır: ad değişse de, aynı adlı iki PS5 olsa da doğru PS5 bulunur.
    public let hostId: String?
    /// libchiaki hedefi (`ConsoleTarget`): PS4 ya da PS5 ve PS4'ün protokol sürümü. PS4 desteğinden önceki kayıtlarda yok:
    /// PS5.
    public let target: Int?

    public init(host: String, name: String, registKey: Data, morning: Data, hostId: String? = nil, target: Int? = nil) {
        self.host = host
        self.name = name
        self.registKey = registKey
        self.morning = morning
        self.hostId = ConsoleIdentity.normalized(hostId)
        self.target = target
    }

    /// Kayıtlı hedef (eski kayıtta PS5).
    public var consoleTarget: Int { target ?? ConsoleTarget.ps5v1 }

    /// Konsolun türü: oturumda `ps5` bayrağı, uyandırmada kapı ve aramada paket buna göre seçilir.
    public var kind: ConsoleKind { ConsoleTarget.kind(of: consoleTarget) }

    /// Uyandırma için kayıt anahtarının onaltılık değeri.
    public var wakeCredential: UInt64? {
        let end = registKey.firstIndex(of: 0) ?? registKey.endIndex
        return UInt64(String(decoding: registKey[..<end], as: UTF8.self), radix: 16)
    }

    /// Aynı kayıt (anahtarlar, kimlik) yeni adreste.
    public func withHost(_ newHost: String) -> RegisteredConsole {
        RegisteredConsole(host: newHost, name: name, registKey: registKey, morning: morning, hostId: hostId, target: target)
    }
}

/// Kayıt aramasının (SRC2/SRC3, UDP 9295) gidiş yolu. Windows `RegistSearch`, Android `RegistSearch` ile aynı.
public enum RegistSearch: Equatable, Sendable {
    /// Konsolun adresine bağlı soketten (chiaki-ng arayüzünün varsayılanı): yanıt yalnız o adres ve kapıdan alınır.
    case direct
    /// Konsolun adresine bağlanmamış soketten: yanıt hangi adresten gelirse alınır.
    case open
    /// 255.255.255.255'e yayın (chiaki-ng'nin elle kayıttaki yayın adresi): konsol doğrudan aramaya yanıt vermiyorsa.
    /// Kayıt isteği yanıt veren adrese gider.
    case broadcast
}

/// Kayıt planının bir adımı: aramanın hangi hedefle (`ConsoleTarget`) ve hangi yoldan gideceği.
public struct SearchStep: Equatable, Sendable {
    public let target: Int
    public let mode: RegistSearch
    public var kind: ConsoleKind { ConsoleTarget.kind(of: target) }
}

public enum Registration {
    /// Kod PS5'e gitmeden biten aşama (arama tek UDP paketiyle yapılır); paket kaybında yeniden denemek güvenlidir.
    ///
    /// Yalnız arama yanıtsız kaldıysa (`noAnswer`) yeniden denenir. PS5 aramaya bir kez yanıt verdikten sonra yeni aramayı
    /// reddeder ("Connection refused"); eskiden PS5 yanıt verip bağlantı açılamayınca iki deneme daha yapılıyor, ikisi de
    /// reddediliyor ve kullanıcı ilk (asıl) hata yerine "Connection refused"u görüp PS5'in bağlanmayı reddettiğini
    /// sanıyordu (GitHub #590: 12 eşleştirmenin hepsinde 2. ve 3. deneme reddedildi, hiçbiri tutmadı).
    static let searchAttempts = 3
    static let broadcastHost = "255.255.255.255"

    /// Kaçıncı denemede aramanın hangi yoldan gideceği. PS5: hep `.direct` (değişmedi). PS4: önce doğrudan, yanıt yoksa
    /// bağlanmamış soketten, o da yanıtsızsa yayınla (IPv6 adreste yayın yok). İlk gerçek PS4 denemesinde (#1576, Windows
    /// beta.117) PS4 aramada bulundu ama doğrudan kayıt aramasına üç kez yanıt vermedi.
    static func searchMode(kind: ConsoleKind, attempt: Int, host: String) -> RegistSearch {
        if kind == .ps5 || attempt <= 1 { return .direct }
        if attempt == 2 || host.contains(":") { return .open }
        return .broadcast
    }

    /// Aramanın gönderileceği adres: yayında 255.255.255.255, yoksa konsolun adresi.
    static func searchHost(_ host: String, mode: RegistSearch) -> String { mode == .broadcast ? broadcastHost : host }

    /// Konsol aramaya yanıt verdikten sonra mı düştü (kod, hesap, bağlantı ya da yanıt hatası).
    static func consoleAnswered(_ kind: RegistrationError.Kind) -> Bool {
        [.wrongAccount, .wrongCode, .inUse, .versionMismatch, .consoleCrashed, .pairingClosed, .connectFailed, .noReply]
            .contains(kind)
    }

    /// Önceki denemenin hatası mı gösterilsin: yedek yol (bağlanmamış soket, yayın) konsola hiç ulaşmadan düştüyse (ör.
    /// yayın bu ağda gönderilemedi, iPhone'da yayın izni yok) asıl hata önceki denemenin "yanıt vermedi"sidir.
    static func keepPrevious(_ previous: RegistrationError.Kind, current: RegistrationError.Kind, mode: RegistSearch) -> Bool {
        mode != .direct && previous == .noAnswer && !consoleAnswered(current)
    }

    /// Yedek yolla yapılan denemenin günlük satırı.
    static func searchNote(kind: ConsoleKind, mode: RegistSearch, attempt: Int) -> String {
        switch mode {
        case .open: return "\(kind.displayName) kayıt araması bağlanmamış soketle (deneme \(attempt))"
        case .broadcast: return "\(kind.displayName) kayıt araması ağa yayınla, \(broadcastHost) (deneme \(attempt))"
        case .direct: return "\(kind.displayName) kayıt araması doğrudan (deneme \(attempt))"
        }
    }

    /// Bu hatadan sonra aynı kodla yeniden denensin mi.
    static func shouldRetry(_ error: RegistrationError, attempt: Int) -> Bool {
        error.kind == .noAnswer && attempt < searchAttempts
    }

    /// Kayıt aramasının adımları. Hedef biliniyorsa o türün yolları (`searchMode`: PS5 hep doğrudan; PS4 doğrudan,
    /// bağlanmamış soket, yayın). Bilinmiyorsa (elle yazılan adres yoklamaya yanıt vermedi, kullanıcı "Otomatik" bıraktı) iki
    /// tür sırayla: PS5 doğrudan, PS4 doğrudan, PS5 doğrudan, PS4 bağlanmamış soket, PS5 doğrudan, PS4 yayın (#1672).
    static func searchSteps(target: Int?, host: String) -> [SearchStep] {
        if let target {
            let kind = ConsoleTarget.kind(of: target)
            return (1...searchAttempts).map { SearchStep(target: target, mode: searchMode(kind: kind, attempt: $0, host: host)) }
        }
        return zip(searchSteps(target: ConsoleTarget.ps5v1, host: host), searchSteps(target: ConsoleTarget.ps4v10, host: host))
            .flatMap { [$0.0, $0.1] }
    }

    /// Bu adımdan sonra plan sürsün mü: arama yanıtsız kaldıysa ya da yedek yol (bağlanmamış soket, yayın) konsola
    /// ulaşmadan düştüyse sıradaki adım denenir. Konsol yanıt verdiyse (kod, hesap, bağlantı) durulur.
    static func continues(_ kind: RegistrationError.Kind, mode: RegistSearch, last: Bool) -> Bool {
        !last && (kind == .noAnswer || (mode != .direct && !consoleAnswered(kind)))
    }

    /// Hatanın konsol türü: hedef biliniyorsa onun türü; bilinmiyorsa yalnız konsol bu türün aramasına gerçekten yanıt
    /// verdiyse o adımın türü. "Connection refused" (`pairingClosed`) türü göstermez (kapı kapalı): nil.
    static func failureKind(target: Int?, step: SearchStep, kind: RegistrationError.Kind) -> ConsoleKind? {
        if let target { return ConsoleTarget.kind(of: target) }
        return consoleAnswered(kind) && kind != .pairingClosed ? step.kind : nil
    }

    /// Planın günlük satırı: tür bilinmiyorken her adım, biliniyorken yalnız yedek yollar yazılır.
    static func stepNote(target: Int?, step: SearchStep, attempt: Int) -> String? {
        target == nil || step.mode != .direct ? searchNote(kind: step.kind, mode: step.mode, attempt: attempt) : nil
    }

    private static func modeName(_ mode: RegistSearch) -> String {
        switch mode {
        case .direct: return "doğrudan"
        case .open: return "bağlanmamış soket"
        case .broadcast: return "yayın"
        }
    }

    /// Planı yürütür: `once` tek bir aramayı ve kaydı dener (libchiaki; testte sahte konsol), başarısızsa
    /// `RegistrationError` atar. Dönen kayıt yanıt veren türün hedefini taşır.
    static func runSteps(host: String, target: Int?, log: (String) -> Void = { _ in },
                         pause: () async -> Void = {},
                         once: (SearchStep) async throws -> RegisteredConsole) async throws -> RegisteredConsole {
        let steps = searchSteps(target: target, host: host)
        if target == nil { log("Konsol türü bilinmiyor (\(host) yoklamaya yanıt vermedi): kayıt araması PS5 ve PS4 yollarıyla denenecek") }
        var previous: RegistrationError?
        for (index, step) in steps.enumerated() {
            if let note = stepNote(target: target, step: step, attempt: index + 1) { log(note) }
            do {
                return try await once(step)
            } catch var error as RegistrationError {
                error.console = failureKind(target: target, step: step, kind: error.kind)
                log("\(error.console?.displayName ?? "Konsol") kaydı başarısız (\(host), \(step.kind.displayName) \(modeName(step.mode)), deneme \(index + 1)): \(error)")
                guard continues(error.kind, mode: step.mode, last: index == steps.count - 1) else {
                    if let previous, keepPrevious(previous.kind, current: error.kind, mode: step.mode) { throw previous }
                    throw error
                }
                if error.kind == .noAnswer { previous = error }
            }
            await pause()
        }
        throw previous ?? RegistrationError(.failed, console: target.map { ConsoleTarget.kind(of: $0) })
    }

    /// PS5'in (ya da PS4'ün) "Cihazı Bağla" ekranındaki 8 haneli kodla kayıt olur. Başarısızlıkta `RegistrationError`;
    /// her deneme ve sonucu remoteplay.log'a yazılır.
    ///
    /// `target`: konsolun hedefi (`ConsoleTarget`, aramada bulunan `ConsoleInfo.target` ya da elle eklemede seçilen tür).
    /// Verilmezse adres bir kez sorulur (PS5 ve PS4); yanıt yoksa tür bilinmiyor sayılır ve kayıt araması iki türle denenir
    /// (#1672; eskiden PS5 sayılıyor, elle adresi yazılan PS4'e PS5 araması gidiyordu).
    public static func register(host: String, accountId: Data, pin: UInt32, target: Int? = nil) async throws -> RegisteredConsole {
        let resolved: Int?
        if let target { resolved = target } else { resolved = await probeTarget(host: host) }
        let kind = resolved.map { ConsoleTarget.kind(of: $0).displayName } ?? "Konsol"
        RemotePlayLog.write("\(kind) kaydı başlıyor: \(host), hesap kimliği \(accountId.base64EncodedString())"
                            + (resolved.map { kind == "PS5" ? "" : " (hedef \($0))" } ?? " (tür bilinmiyor)"))
        guard accountId.count == 8 else {
            let error = RegistrationError(.failed, detail: "PSN account id must be 8 bytes (\(accountId.count))",
                                          console: resolved.map { ConsoleTarget.kind(of: $0) })
            RemotePlayLog.write("\(kind) kaydı başarısız (\(host)): \(error)")
            throw error
        }
        return try await runSteps(host: host, target: resolved, log: { RemotePlayLog.write($0) },
                                  pause: { try? await Task.sleep(for: .milliseconds(500)) }) { step in
            let console = try await registerOnce(host: searchHost(host, mode: step.mode), accountId: accountId, pin: pin,
                                                 target: step.target, broadcast: step.mode != .direct)
            RemotePlayLog.write("\(step.kind.displayName) kaydı tamam (\(host)): \(console.name)")
            return console.withHost(host)
        }
    }

    /// PS5'in gösterdiği 8 haneli kodu okur. Boşluk, tire ve nokta atlanır; başka bir karakter ya da 8'den farklı
    /// hane sayısı nil. Başka yazı sistemlerinin onluk rakamları da kabul edilir.
    public static func pin(from text: String) -> UInt32? {
        var digits = ""
        for character in text {
            if character.isWhitespace || "-–._".contains(character) { continue }
            guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1,
                  scalar.properties.numericType == .decimal, let value = character.wholeNumberValue else { return nil }
            digits += String(value)
        }
        guard digits.count == 8 else { return nil }
        return UInt32(digits)
    }

    /// Adresteki konsolun hedefi: adres PS5 ve PS4 aramasıyla bir kez sorulur; yanıt yoksa nil (tür bilinmiyor).
    static func probeTarget(host: String) async -> Int? {
        await Console.discover(timeout: .milliseconds(1500), host: host).first?.target
    }

    /// `broadcast`: arama bağlanmamış soketten gider, yanıt hangi adresten gelirse alınır (libchiaki
    /// `ChiakiRegistInfo.broadcast`; `host` 255.255.255.255 ise ağın tamamına sorulur).
    private static func registerOnce(host: String, accountId: Data, pin: UInt32, target: Int,
                                     broadcast: Bool) async throws -> RegisteredConsole {
        let logger = ChiakiLogger()
        let regist = UnsafeMutablePointer<ChiakiRegist>.allocate(capacity: 1)
        let box = Box()
        var started = false
        defer {
            // Kayıt iş parçacığı geri çağrıdan sonra kapanır; beklemeyi ayrı bir kuyrukta yap.
            let wasStarted = started
            DispatchQueue.global().async {
                if wasStarted { chiaki_regist_fini(regist) }
                regist.deallocate()
                withExtendedLifetime(logger) {}
            }
        }

        // PS5'in red nedeni olaya değil yalnız günlüğe yazılır; olaydan önce aynı iş parçacığında gelir.
        logger.onMessage = { line, isError in
            if let reason = reason(fromLog: line) { box.reason = reason }
            if isError { box.errors.append(line) }
        }

        box.target = target
        return try await withCheckedThrowingContinuation { continuation in
            box.continuation = continuation
            host.withCString { hostPointer in
                var info = ChiakiRegistInfo()
                info.target = ChiakiTarget(rawValue: numericCast(target))
                info.host = hostPointer
                info.broadcast = broadcast
                info.psn_online_id = nil
                copy(accountId, into: &info.psn_account_id)
                info.pin = pin
                info.console_pin = 0
                info.holepunch_info = nil
                info.rudp = nil

                let user = Unmanaged.passRetained(box).toOpaque()
                let error = chiaki_regist_start(regist, logger.pointer, &info, { event, user in
                    guard let user else { return }
                    let box = Unmanaged<Box>.fromOpaque(user).takeRetainedValue()
                    guard let event else {
                        return box.resume(.failure(RegistrationError(.failed, detail: "empty regist event")))
                    }
                    box.finish(event.pointee)
                }, user)
                if error.isSuccess {
                    started = true
                } else {
                    Unmanaged<Box>.fromOpaque(user).release()
                    box.resume(.failure(RegistrationError(.failed, detail: "regist start: \(ChiakiError(code: error))")))
                }
            }
        }
    }

    /// Eşleştirme hatası: ne olduğu (`kind`), PS5'in bildirdiği kod ve iletiye/günlüğe eklenen teknik ayrıntı.
    public struct RegistrationError: Error, Equatable, CustomStringConvertible {
        public enum Kind: String, Sendable {
            /// Sınıflanamayan hata (ayrıntıda libchiaki'nin satırı).
            case failed
            case canceled
            /// PS5 hesabı tanımadı: kod, uygulamada giriş yapılan hesabın PS5 kullanıcısından alınmamış.
            case wrongAccount
            /// PS5 kodu kabul etmedi: kod yanlış ya da süresi dolmuş.
            case wrongCode
            /// PS5 arama paketine yanıt vermedi: kod PS5'e hiç ulaşmadı (kapalı, dinlenme modunda, başka ağda).
            case noAnswer
            /// PS5 ağda ama aramayı reddetti ("Connection refused"): Cihazı Eşleştir ekranı açık değil, kodun süresi dolmuş
            /// ya da PS5 dinlenme modunda. Yeniden denemek aynı yere çıkar; ekran yeniden açılıp yeni kod girilmelidir.
            case pairingClosed
            /// PS5 aramaya yanıt verdi ama eşleştirme bağlantısı (TCP 9295) açılamadı.
            case connectFailed
            /// Bu cihazda yeni bağlantı için boş port ya da soket kalmadı (GitHub #590'daki şikâyet); yeniden başlatmak çözer.
            case noFreePort
            /// PS5 isteği aldı ama yanıtı zamanında gelmedi.
            case noReply
            case inUse
            case consoleCrashed
            case versionMismatch
            /// Girilen adres çözülemedi (yanlış yazılmış IP).
            case badAddress
            /// macOS yerel ağ izni kapalı: paket ağa hiç çıkamadı.
            case localNetworkBlocked
        }

        public let kind: Kind
        /// PS5'in bildirdiği RP-Application-Reason (ör. 0x80108b09); PS5 yanıt vermediyse nil.
        public let reason: UInt32?
        public let detail: String?
        /// Hatanın hangi konsol türüne ait olduğu (iletideki ad bununla yazılır, `ConsoleKind.label`); elle yazılan adreste
        /// tür bilinmiyor ve konsol hiçbir aramaya yanıt vermediyse nil ("Konsol yanıt vermedi", #1672).
        public var console: ConsoleKind?

        public init(_ kind: Kind, reason: UInt32? = nil, detail: String? = nil, console: ConsoleKind? = .ps5) {
            self.kind = kind
            self.reason = reason
            self.detail = detail
            self.console = console
        }

        public var description: String { detail.map { "\(kind.rawValue): \($0)" } ?? kind.rawValue }
    }

    static let reasonPrefix = "Reported Application Reason: "

    /// Boş port ya da soket kalmadığını söyleyen hata metinleri (macOS/Linux strerror ve Windows WSA kodları:
    /// 10049 WSAEADDRNOTAVAIL, 10055 WSAENOBUFS, 10024 WSAEMFILE).
    static let noFreePortErrors = ["assign requested address", "No buffer space", "Too many open files",
                                   "WSA error 10049", "WSA error 10055", "WSA error 10024"]

    /// PS5'in kodundan ve libchiaki'nin hata satırlarından hatanın türü.
    static func kind(reason: UInt32?, errors: [String]) -> RegistrationError.Kind {
        if let reason {
            switch reason {
            case UInt32(CHIAKI_RP_APPLICATION_REASON_INVALID_PSN_ID): return .wrongAccount
            case UInt32(CHIAKI_RP_APPLICATION_REASON_REGIST_FAILED): return .wrongCode
            case UInt32(CHIAKI_RP_APPLICATION_REASON_IN_USE): return .inUse
            case UInt32(CHIAKI_RP_APPLICATION_REASON_RP_VERSION): return .versionMismatch
            case UInt32(CHIAKI_RP_APPLICATION_REASON_CRASH): return .consoleCrashed
            default: return .failed
            }
        }
        func any(_ needles: [String]) -> Bool { errors.contains { line in needles.contains { line.contains($0) } } }
        if any(["getaddrinfo"]) { return .badAddress }
        // macOS yerel ağ izni yoksa paket gönderilemez: "No route to host" ya da "Operation not permitted".
        // libchiaki eskiden bağlantı hatasının nedenini yazmıyordu ("Network error"); yama (third-party/patches/
        // chiaki-regist-connect-retry.patch) errno'yu satıra ekler, bu sınıflama ancak onunla işler.
        if any(["send search", "for search", "Regist connect failed"]) && any(["No route to host", "not permitted"]) {
            return .localNetworkBlocked
        }
        if any(["send search", "for search", "Regist connect failed", "search response"]) && any(noFreePortErrors) {
            return .noFreePort
        }
        if any(["search response"]) && any(["Connection refused", "WSA error 10054"]) { return .pairingClosed }
        if any(["connect for request"]) { return .connectFailed }
        if any(["search response", "connect for search", "failed to send search", "Regist search failed",
                "Regist connect failed"]) { return .noAnswer }
        if any(["response HTTP header", "receiving response content", "receive response content"]) { return .noReply }
        return .failed
    }

    /// İletiye eklenen ayrıntı: PS5'in kodu, o yoksa libchiaki'nin ilk (en belirleyici) hata satırı.
    static func detail(from errors: [String]) -> String? {
        if let reported = errors.first(where: { $0.contains(reasonPrefix) }), let range = reported.range(of: reasonPrefix) {
            return String(reported[range.upperBound...])
        }
        return errors.first
    }

    /// "Reported Application Reason: 0x80108b02 (...)" satırından nedeni okur.
    static func reason(fromLog line: String) -> UInt32? {
        guard let range = line.range(of: reasonPrefix + "0x") else { return nil }
        return UInt32(line[range.upperBound...].prefix { $0.isHexDigit }, radix: 16)
    }

    /// libchiaki'nin bitiş olayından sonuç (testlerde olay elle kurulur). `target`: kaydın istendiği hedef (kayda yazılır).
    static func result(type: ChiakiRegistEventType, host: ChiakiRegisteredHost?, reason: UInt32?,
                       errors: [String], target: Int = ConsoleTarget.ps5v1) -> Result<RegisteredConsole, RegistrationError> {
        switch type {
        case CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS:
            guard let host else { return .failure(RegistrationError(.failed, detail: "success without host")) }
            let console = RegisteredConsole(host: "", name: string(of: host.server_nickname),
                                            registKey: data(of: host.rp_regist_key), morning: data(of: host.rp_key),
                                            hostId: ConsoleIdentity.hostId(mac: Array(data(of: host.server_mac))),
                                            target: target)
            // Anahtarsız kayıt sonra bağlanamaz; başarı sayılmaz.
            guard console.registKey.contains(where: { $0 != 0 }), console.morning.contains(where: { $0 != 0 }) else {
                return .failure(RegistrationError(.failed, detail: "empty registration key"))
            }
            return .success(console)
        case CHIAKI_REGIST_EVENT_TYPE_FINISHED_CANCELED:
            return .failure(RegistrationError(.canceled, detail: detail(from: errors)))
        default:
            return .failure(RegistrationError(kind(reason: reason, errors: errors), reason: reason, detail: detail(from: errors)))
        }
    }

    private final class Box {
        var continuation: CheckedContinuation<RegisteredConsole, Error>?
        var reason: UInt32?
        var errors: [String] = []
        var target = ConsoleTarget.ps5v1

        func finish(_ event: ChiakiRegistEvent) {
            let host = event.type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS ? event.registered_host?.pointee : nil
            switch Registration.result(type: event.type, host: host, reason: reason, errors: errors, target: target) {
            case .success(let console): resume(.success(console))
            case .failure(let error): resume(.failure(error))
            }
        }

        func resume(_ result: Result<RegisteredConsole, Error>) {
            continuation?.resume(with: result)
            continuation = nil
        }
    }
}
