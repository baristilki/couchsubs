// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.remoteplay

import com.couchsubs.mobile.core.RunningGame
import org.json.JSONObject
import java.net.Inet4Address
import java.util.Base64
import java.net.NetworkInterface

/**
 * Ağda bulunan PS5 ya da PS4. [runningAppTitleId] ve [runningAppName]: o an çalışan uygulama (keşif yanıtındaki
 * `running-app-titleid`, `running-app-name`); ana ekranda ya da dinlenme modunda null. [hostId]: konsolun değişmeyen kimliği
 * (keşif yanıtındaki `host-id`, yani MAC adresi; bkz. [ConsoleIdentity.normalized]); yanıtta yoksa null. [target]: libchiaki
 * hedefi ([ConsoleTarget]); yoksa PS5.
 */
data class ConsoleInfo(
    val host: String,
    val name: String,
    val isAwake: Boolean,
    val runningAppTitleId: String? = null,
    val runningAppName: String? = null,
    val hostId: String? = null,
    val target: Int? = null,
) {
    /** Konsolun türü (hedef bilinmiyorsa PS5). */
    val kind: ConsoleKind get() = ConsoleTarget.kindOf(target ?: ConsoleTarget.PS5_1)
}

/**
 * PS5'e kaydedilmiş bu telefonun bağlantı bilgileri (Windows: RegisteredConsole). Şifreli saklanır. [hostId]: PS5'in
 * değişmeyen kimliği (keşifteki `host-id`, yani PS5'in MAC adresi). Kayıtta PS5'in bildirdiği MAC'ten yazılır; eski
 * kayıtlarda yoktur ve PS5 ilk kez adıyla bulunduğunda öğrenilir. PS5 yeni adreste bununla aranır: ad değişse de, aynı
 * adlı iki PS5 olsa da doğru PS5 bulunur.
 */
class RegisteredConsole(
    val host: String,
    val name: String,
    val registKey: ByteArray,
    val morning: ByteArray,
    hostId: String? = null,
    /** libchiaki hedefi ([ConsoleTarget]): PS4 ya da PS5 ve PS4'ün protokol sürümü. PS4 desteğinden önceki kayıtlarda yok: PS5. */
    val target: Int? = null,
) {
    val hostId: String? = ConsoleIdentity.normalized(hostId)

    /** Kayıtlı hedef (eski kayıtta PS5). */
    val consoleTarget: Int get() = target ?: ConsoleTarget.PS5_1

    /** Konsolun türü: oturumda ps5 bayrağı, uyandırmada kapı ve aramada paket buna göre seçilir. */
    val kind: ConsoleKind get() = ConsoleTarget.kindOf(consoleTarget)

    /** Uyandırma için kayıt anahtarının onaltılık değeri. */
    val wakeCredential: Long?
        get() {
            val end = registKey.indexOf(0).let { if (it < 0) registKey.size else it }
            val text = String(registKey, 0, end, Charsets.US_ASCII)
            return try {
                java.lang.Long.parseUnsignedLong(text, 16)
            } catch (error: NumberFormatException) {
                null
            }
        }

    fun withHost(newHost: String) = RegisteredConsole(newHost, name, registKey, morning, hostId, target)

    /** Saklanan biçim (AppSettings, şifreli). */
    fun toJson(): String = JSONObject().put("host", host).put("name", name)
        .put("registKey", Base64.getEncoder().encodeToString(registKey))
        .put("morning", Base64.getEncoder().encodeToString(morning))
        .apply { hostId?.let { put("hostId", it) } }
        .apply { target?.let { put("target", it) } }.toString()

    companion object {
        /** Saklanan kayıt; okunamazsa null. Eski kayıtlarda "hostId" yok: PS5 ilk kez adıyla bulununca yazılır ([ConsoleIdentity]). */
        fun fromJson(text: String): RegisteredConsole? = try {
            val json = JSONObject(text)
            RegisteredConsole(
                json.getString("host"), json.getString("name"),
                Base64.getDecoder().decode(json.getString("registKey")), Base64.getDecoder().decode(json.getString("morning")),
                json.optString("hostId").ifEmpty { null },
                if (json.has("target")) json.getInt("target") else null,
            )
        } catch (error: Exception) {
            null
        }
    }
}

/**
 * Kaydın kullanıcıya anlatılan sonucu (Windows: RegistrationFailure). [PAIRING_CLOSED]: PS5 ağda ama aramayı reddetti
 * (Cihazı Eşleştir ekranı kapalı ya da PS5 dinlenmede); [CONNECT_FAILED]: PS5 aramaya yanıt verdi ama eşleştirme
 * bağlantısı açılamadı; [NO_FREE_PORT]: telefonda boş port ya da soket kalmadı (GitHub #590).
 */
enum class RegistrationFailure {
    WRONG_ACCOUNT, WRONG_CODE, IN_USE, VERSION_MISMATCH, CONSOLE_CRASHED, BAD_ADDRESS, NO_ANSWER, NO_REPLY,
    PAIRING_CLOSED, CONNECT_FAILED, NO_FREE_PORT, FAILED,
}

/**
 * [console]: hatanın hangi konsol türüne ait olduğu (iletideki ad bununla yazılır, [ConsoleKind.label]); elle yazılan adreste
 * tür bilinmiyor ve konsol hiçbir aramaya yanıt vermediyse null ("Konsol yanıt vermedi", #1672).
 */
class RegistrationException(val failure: RegistrationFailure, val reason: Int? = null, val detail: String? = null,
    val console: ConsoleKind? = ConsoleKind.PS5) :
    Exception("${console?.displayName ?: "Console"} registration failed: $failure ${detail ?: ""}")

/** Kayıt planının bir adımı: aramanın hangi hedefle ([ConsoleTarget]) ve hangi yoldan gideceği. */
data class SearchStep(val target: Int, val mode: RegistSearch) {
    val kind: ConsoleKind get() = ConsoleTarget.kindOf(target)
}

/** Kayıt aramasının (SRC2/SRC3, UDP 9295) gidiş yolu. Windows `RegistSearch`, Mac/iPhone `RegistSearch` ile aynı. */
enum class RegistSearch {
    /** Konsolun adresine bağlı soketten (chiaki-ng arayüzünün varsayılanı): yanıt yalnız o adres ve kapıdan alınır. */
    DIRECT,
    /** Konsolun adresine bağlanmamış soketten: yanıt hangi adresten gelirse alınır. */
    OPEN,
    /**
     * 255.255.255.255'e yayın (chiaki-ng'nin elle kayıttaki yayın adresi): konsol doğrudan aramaya yanıt vermiyorsa. Kayıt
     * isteği yanıt veren adrese gider.
     */
    BROADCAST,
}

/** Kurulumdaki konsol aramasının günlük satırı (Windows ve Mac/iPhone `ConsoleSearchLog` ile aynı); PS4'te kayıt hedefi de yazılır. */
object ConsoleSearchLog {
    fun line(found: List<ConsoleInfo>): String = "Konsol araması: " + if (found.isEmpty()) "bulunamadı" else
        found.joinToString(", ") { console ->
            "${console.name} ${console.host}" +
                (if (console.kind == ConsoleKind.PS4) " (PS4, hedef ${console.target ?: ConsoleTarget.PS4_10})" else "") +
                (if (console.isAwake) "" else " (dinlenmede)")
        }
}

object Registration {
    private const val INVALID_PSN_ID = 0x80108b02.toInt()
    private const val REGIST_FAILED = 0x80108b09.toInt()
    private const val IN_USE = 0x80108b10.toInt()
    private const val VERSION = 0x80108b11.toInt()
    private const val CRASH = 0x80108b15.toInt()
    private const val SEARCH_ATTEMPTS = 3
    const val BROADCAST_HOST = "255.255.255.255"
    private const val REASON_PREFIX = "Reported Application Reason: "
    /** Boş port ya da soket kalmadığını söyleyen strerror metinleri (EADDRNOTAVAIL, ENOBUFS, EMFILE). */
    private val NO_FREE_PORT_ERRORS = arrayOf("assign requested address", "No buffer space", "Too many open files")

    /**
     * Bu hatadan sonra aynı kodla yeniden denensin mi. Yalnız arama yanıtsız kaldıysa: PS5 aramaya bir kez yanıt verdikten
     * sonra yeni aramayı reddeder; eskiden yapılan iki deneme daha hep reddediliyor ve kullanıcı asıl hata yerine
     * "Connection refused"u görüp PS5'in bağlanmayı reddettiğini sanıyordu (GitHub #590).
     */
    fun shouldRetry(failure: RegistrationFailure, attempt: Int) = failure == RegistrationFailure.NO_ANSWER && attempt < SEARCH_ATTEMPTS

    /**
     * Kaçıncı denemede aramanın hangi yoldan gideceği. PS5: hep [RegistSearch.DIRECT] (değişmedi). PS4: önce doğrudan, yanıt
     * yoksa bağlanmamış soketten, o da yanıtsızsa yayınla (IPv6 adreste yayın yok). İlk gerçek PS4 denemesinde (#1576, Windows
     * beta.117) PS4 aramada bulundu ama doğrudan kayıt aramasına üç kez yanıt vermedi.
     */
    fun searchMode(kind: ConsoleKind, attempt: Int, host: String): RegistSearch = when {
        kind == ConsoleKind.PS5 || attempt <= 1 -> RegistSearch.DIRECT
        attempt == 2 || host.contains(':') -> RegistSearch.OPEN
        else -> RegistSearch.BROADCAST
    }

    /** Aramanın gönderileceği adres: yayında 255.255.255.255, yoksa konsolun adresi. */
    fun searchHost(host: String, mode: RegistSearch) = if (mode == RegistSearch.BROADCAST) BROADCAST_HOST else host

    /** Konsol aramaya yanıt verdikten sonra mı düştü (kod, hesap, bağlantı ya da yanıt hatası). */
    fun consoleAnswered(failure: RegistrationFailure) = failure in setOf(
        RegistrationFailure.WRONG_ACCOUNT, RegistrationFailure.WRONG_CODE, RegistrationFailure.IN_USE,
        RegistrationFailure.VERSION_MISMATCH, RegistrationFailure.CONSOLE_CRASHED, RegistrationFailure.PAIRING_CLOSED,
        RegistrationFailure.CONNECT_FAILED, RegistrationFailure.NO_REPLY,
    )

    /**
     * Önceki denemenin hatası mı gösterilsin: yedek yol (bağlanmamış soket, yayın) konsola hiç ulaşmadan düştüyse (ör. yayın
     * bu ağda gönderilemedi) asıl hata önceki denemenin "yanıt vermedi"sidir.
     */
    fun keepPrevious(previous: RegistrationFailure, current: RegistrationFailure, mode: RegistSearch) =
        mode != RegistSearch.DIRECT && previous == RegistrationFailure.NO_ANSWER && !consoleAnswered(current)

    /** Yedek yolla yapılan denemenin günlük satırı. */
    fun searchNote(kind: ConsoleKind, mode: RegistSearch, attempt: Int) = when (mode) {
        RegistSearch.OPEN -> "${kind.displayName} kayıt araması bağlanmamış soketle (deneme $attempt)"
        RegistSearch.BROADCAST -> "${kind.displayName} kayıt araması ağa yayınla, $BROADCAST_HOST (deneme $attempt)"
        RegistSearch.DIRECT -> "${kind.displayName} kayıt araması doğrudan (deneme $attempt)"
    }

    /** PS5'in gösterdiği 8 haneli kod; boşluk, tire, nokta atlanır. Başka karakter ya da 8'den farklı hane: null. */
    fun parsePin(text: String?): Int? {
        if (text == null) return null
        val digits = StringBuilder(8)
        var index = 0
        while (index < text.length) {
            val codePoint = text.codePointAt(index)
            index += Character.charCount(codePoint)
            if (Character.isWhitespace(codePoint) || codePoint.toChar() in "-–._") continue
            if (Character.getType(codePoint) != Character.DECIMAL_DIGIT_NUMBER.toInt()) return null
            digits.append(Character.digit(codePoint, 10))
        }
        return if (digits.length == 8) digits.toString().toLong().toInt() else null
    }

    /** PS5'in bildirdiği nedenden ya da libchiaki'nin hata satırlarından kullanıcıya anlatılacak hata. */
    fun failureFrom(reason: Int?, errors: List<String>): RegistrationFailure {
        fun any(vararg needles: String) = errors.any { line -> needles.any { line.contains(it) } }
        return when {
            reason == INVALID_PSN_ID -> RegistrationFailure.WRONG_ACCOUNT
            reason == REGIST_FAILED -> RegistrationFailure.WRONG_CODE
            reason == IN_USE -> RegistrationFailure.IN_USE
            reason == VERSION -> RegistrationFailure.VERSION_MISMATCH
            reason == CRASH -> RegistrationFailure.CONSOLE_CRASHED
            reason != null -> RegistrationFailure.FAILED
            any("getaddrinfo") -> RegistrationFailure.BAD_ADDRESS
            // Nedeni (errno) libchiaki yaması yazar (third-party/patches/chiaki-regist-connect-retry.patch).
            any("send search", "for search", "Regist connect failed", "search response") && any(*NO_FREE_PORT_ERRORS) ->
                RegistrationFailure.NO_FREE_PORT
            any("search response") && any("Connection refused") -> RegistrationFailure.PAIRING_CLOSED
            // PS5 aramaya yanıt verdi, bağlantı açılamadı: "PS5 yanıt vermedi" değildir.
            any("connect for request") -> RegistrationFailure.CONNECT_FAILED
            any("search response", "connect for search", "send search", "Regist search failed", "Regist connect failed") ->
                RegistrationFailure.NO_ANSWER
            any("response HTTP header", "receiving response content", "receive response content") -> RegistrationFailure.NO_REPLY
            else -> RegistrationFailure.FAILED
        }
    }

    fun detailFrom(errors: List<String>): String? {
        errors.firstOrNull { it.contains(REASON_PREFIX) }?.let { return it.substringAfter(REASON_PREFIX) }
        return errors.firstOrNull()
    }

    /**
     * Adresteki konsolun hedefi: adres PS5 ve PS4 aramasıyla bir kez sorulur; yanıt yoksa null (tür bilinmiyor: kayıt araması
     * iki türle de denenir, [searchSteps]). Eskiden yanıtsız adres PS5 sayılıyor, elle adresi yazılan PS4'e PS5 araması
     * gidiyordu (#1672).
     */
    fun probeTarget(host: String): Int? =
        ConsoleDiscovery.discover(host, 1500, ConsoleKind.ALL).firstOrNull()?.target

    /**
     * Kayıt aramasının adımları. Hedef biliniyorsa o türün yolları ([searchMode]: PS5 hep doğrudan; PS4 doğrudan, bağlanmamış
     * soket, yayın). Bilinmiyorsa (elle yazılan adres yoklamaya yanıt vermedi, kullanıcı "Otomatik" bıraktı) iki tür sırayla:
     * PS5 doğrudan, PS4 doğrudan, PS5 doğrudan, PS4 bağlanmamış soket, PS5 doğrudan, PS4 yayın (#1672).
     */
    fun searchSteps(target: Int?, host: String): List<SearchStep> {
        if (target != null) {
            val kind = ConsoleTarget.kindOf(target)
            return (1..SEARCH_ATTEMPTS).map { SearchStep(target, searchMode(kind, it, host)) }
        }
        return searchSteps(ConsoleTarget.PS5_1, host).zip(searchSteps(ConsoleTarget.PS4_10, host)).flatMap { listOf(it.first, it.second) }
    }

    /**
     * Bu adımdan sonra plan sürsün mü: arama yanıtsız kaldıysa ya da yedek yol (bağlanmamış soket, yayın) konsola ulaşmadan
     * düştüyse (ör. yayın bu ağda gönderilemedi) sıradaki adım denenir. Konsol yanıt verdiyse (kod, hesap, bağlantı) durulur.
     */
    fun continues(failure: RegistrationFailure, mode: RegistSearch, last: Boolean) =
        !last && (failure == RegistrationFailure.NO_ANSWER || (mode != RegistSearch.DIRECT && !consoleAnswered(failure)))

    /**
     * Hatanın konsol türü: hedef biliniyorsa onun türü; bilinmiyorsa yalnız konsol bu türün aramasına gerçekten yanıt verdiyse
     * o adımın türü. "Connection refused" ([RegistrationFailure.PAIRING_CLOSED]) türü göstermez (kapı kapalı), null.
     */
    fun failureKind(target: Int?, step: SearchStep, failure: RegistrationFailure): ConsoleKind? = when {
        target != null -> ConsoleTarget.kindOf(target)
        consoleAnswered(failure) && failure != RegistrationFailure.PAIRING_CLOSED -> step.kind
        else -> null
    }

    /** Planın günlük satırı: tür bilinmiyorken her adım, biliniyorken yalnız yedek yollar yazılır. */
    fun stepNote(target: Int?, step: SearchStep, attempt: Int): String? =
        if (target == null || step.mode != RegistSearch.DIRECT) searchNote(step.kind, step.mode, attempt) else null

    /**
     * Planı yürütür: [once] tek bir aramayı ve kaydı dener (yerel kütüphane; testte sahte konsol), başarısızsa
     * [RegistrationException] atar. Dönen kayıt yanıt veren türün hedefini taşır.
     */
    fun runSteps(host: String, target: Int?, log: (String) -> Unit = {}, pause: () -> Unit = {},
                 once: (step: SearchStep) -> RegisteredConsole): RegisteredConsole {
        val steps = searchSteps(target, host)
        if (target == null) log("Konsol türü bilinmiyor ($host yoklamaya yanıt vermedi): kayıt araması PS5 ve PS4 yollarıyla denenecek")
        var previous: RegistrationException? = null
        for ((index, step) in steps.withIndex()) {
            stepNote(target, step, index + 1)?.let(log)
            val error = try {
                return once(step)
            } catch (error: RegistrationException) {
                error
            }
            val kind = failureKind(target, step, error.failure)
            val failure = RegistrationException(error.failure, error.reason, error.detail, kind)
            log("${kind?.displayName ?: "Konsol"} kaydı başarısız ($host, ${step.kind.displayName} ${modeName(step.mode)}, deneme ${index + 1}): ${error.failure} ${error.detail ?: ""}".trimEnd())
            if (!continues(error.failure, step.mode, index == steps.lastIndex)) {
                val earlier = previous
                if (earlier != null && keepPrevious(earlier.failure, error.failure, step.mode)) throw earlier
                throw failure
            }
            if (error.failure == RegistrationFailure.NO_ANSWER) previous = failure
            pause()
        }
        throw previous ?: RegistrationException(RegistrationFailure.FAILED, console = if (target == null) null else ConsoleTarget.kindOf(target))
    }

    private fun modeName(mode: RegistSearch) = when (mode) {
        RegistSearch.DIRECT -> "doğrudan"
        RegistSearch.OPEN -> "bağlanmamış soket"
        RegistSearch.BROADCAST -> "yayın"
    }

    /**
     * PS5'in (ya da PS4'ün) "Cihazı Bağla" ekranındaki kodla kayıt olur (bloklar, en çok ~30 sn × deneme). [target]: konsolun
     * hedefi (aramada bulunan [ConsoleInfo.target] ya da elle eklemede seçilen tür); verilmezse adres bir kez sorulur, yanıt
     * yoksa tür bilinmiyor sayılır ve arama iki türle denenir (#1672).
     */
    fun register(host: String, accountId: ByteArray, pin: Int, target: Int? = null): RegisteredConsole {
        require(accountId.size == 8) { "PSN account id must be 8 bytes" }
        if (!NativeBridge.available) throw RegistrationException(RegistrationFailure.FAILED, detail = "native library missing")
        val resolved = target ?: probeTarget(host)
        fun log(line: String) = runCatching { android.util.Log.i("CouchSubsSession", line) }.let { }
        log("${resolved?.let { ConsoleTarget.kindOf(it).displayName } ?: "Konsol"} kaydı başlıyor: $host" +
            (if (target == null && resolved != null) " (tür yoklamayla bulundu)" else if (target != null) " (tür seçili ya da aramada bulundu)" else ""))
        return runSteps(host, resolved, ::log, { Thread.sleep(500) }) { step ->
            val kind = step.kind
            val outcome = NativeOutcome()
            NativeBridge.register(searchHost(host, step.mode), accountId, pin, step.target, step.mode != RegistSearch.DIRECT, outcome)
            if (outcome.code == 0) {
                log("${kind.displayName} kaydı tamam ($host)")
                return@runSteps RegisteredConsole(host, outcome.nickname ?: kind.displayName, outcome.registKey!!, outcome.morning!!,
                    ConsoleIdentity.fromMac(outcome.serverMac), step.target)
            }
            val lines = outcome.errorLines
            val reported = if (outcome.code == 1 && outcome.reason != 0) outcome.reason else null
            val failure = when (outcome.code) {
                1 -> failureFrom(reported, lines)
                2 -> RegistrationFailure.NO_REPLY
                else -> RegistrationFailure.FAILED
            }
            throw RegistrationException(failure, reported, detailFrom(lines), kind)
        }
    }
}

/** PS5 ve PS4'ü ağda arar ve uyandırır (libchiaki'nin arama protokolü). */
object ConsoleDiscovery {
    /**
     * [host] verilirse yalnız ona, yoksa telefonun bulunduğu /24 ağın bütün adreslerine sorar (bloklar). [kinds]: aranan türler
     * (kurulumda ikisi; kayıtlı konsol yalnız kendi türüyle aranır, PS5 kaydında ağa giden paket değişmez).
     */
    fun discover(host: String?, timeoutMs: Int = 2000, kinds: Collection<ConsoleKind> = ConsoleKind.ALL): List<ConsoleInfo> {
        if (!NativeBridge.available) return emptyList()
        val targets = if (host != null) listOf(host) else subnetAddresses()
        if (targets.isEmpty()) return emptyList()
        val found = NativeBridge.discover(targets.toTypedArray(), timeoutMs, ConsoleKind.nativeMask(kinds))?.mapNotNull { line ->
            parseLine(line)
        } ?: emptyList()
        NetworkLoad.shared.discovery(SweepPacing.isSweep(targets.size),
            SweepPacing.plannedPackets(targets.size, timeoutMs) * kinds.toSet().size.coerceAtLeast(1))
        return found
    }

    /**
     * "adres\tad\tuyanık(0/1)[\toyun kimliği\toyun adı[\thost-id[\ttür(4/5)\tsistem sürümü]]]" (yerel kütüphanenin yanıt
     * satırı). Tür yoksa PS5.
     */
    fun parseLine(line: String): ConsoleInfo? {
        val parts = line.split('\t')
        if (parts.size < 3) return null
        val target = parts.getOrNull(6)?.ifEmpty { null }?.let { kind ->
            ConsoleTarget.from(if (kind == "4") ConsoleKind.PS4 else ConsoleKind.PS5, parts.getOrNull(7)?.ifEmpty { null })
        }
        return ConsoleInfo(parts[0], parts[1], parts[2] == "1", parts.getOrNull(3)?.ifEmpty { null }, parts.getOrNull(4)?.ifEmpty { null },
            ConsoleIdentity.normalized(parts.getOrNull(5)), target)
    }

    /**
     * PS5'te o an çalışan oyun (bloklar; ortak havuz için): kayıtlı adrese sorulur. Yoklama yalnız PS5'e bağlıyken yapılır:
     * ağ taranmaz (#1366; PS5 zaten kayıtlı adreste, adresi değişirse oturumun kendi araması bulur). Eskiden her yoklama yeni
     * bir arayıcıyla geldiği için kayıtlı adres keşfe yanıt vermeyince iki dakikada bir bütün ağ taranıyordu.
     */
    fun runningGame(finder: ConsoleFinder): RunningGame? =
        finder.locate(sweep = false).info?.let { RunningGame.create(it.runningAppTitleId, it.runningAppName) }

    fun wake(console: RegisteredConsole) {
        val credential = console.wakeCredential ?: throw IllegalStateException("Registration key is not a wake credential")
        NativeBridge.wake(console.host, credential, console.kind == ConsoleKind.PS5)
    }

    /**
     * Kimliksiz (eski) kayıttaki PS5: adı tek eşleşen; emin değilse null (GitHub #425). Kimlikli kayıt için
     * [ConsoleIdentity.pickMoved].
     */
    fun pickMoved(found: List<ConsoleInfo>, name: String): ConsoleInfo? =
        ConsoleIdentity.pickMoved(found, RegisteredConsole("", name, ByteArray(0), ByteArray(0)))

    /** Ad kuralı (boşluk ve harf büyüklüğü gözetilmez; kayıtta ad yoksa her yanıt kabul edilir). */
    fun isRegistered(info: ConsoleInfo, name: String): Boolean = ConsoleIdentity.matchesName(info, name)

    /** Telefonun Wi-Fi ya da Ethernet adresinin /24 ağındaki diğer adresler. */
    fun subnetAddresses(): List<String> {
        val local = localIPv4() ?: return emptyList()
        val prefix = local.substringBeforeLast('.')
        return (1..254).map { "$prefix.$it" }.filter { it != local }
    }

    /** Özel ağdaki (192.168/10/172.16-31) ilk IPv4 adresi; hücresel ve VPN arayüzleri atlanır. */
    fun localIPv4(): String? = try {
        NetworkInterface.getNetworkInterfaces().toList()
            .filter { it.isUp && !it.isLoopback && !it.name.startsWith("rmnet") && !it.name.startsWith("tun") }
            .sortedBy { if (it.name.startsWith("wlan")) 0 else 1 }
            .flatMap { it.inetAddresses.toList() }
            .filterIsInstance<Inet4Address>()
            .map { it.hostAddress ?: "" }
            .firstOrNull { isPrivate(it) }
    } catch (error: Exception) {
        null
    }

    fun isPrivate(address: String): Boolean {
        val parts = address.split('.').mapNotNull { it.toIntOrNull() }
        if (parts.size != 4) return false
        return parts[0] == 10 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && parts[1] in 16..31)
    }
}
