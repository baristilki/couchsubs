// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.remoteplay

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * PS4 desteği: aramada tür ve sistem yazılımından hedef, kayıtta ve oturumda doğru hedef; PS5 kaydı değişmez (Mac/iPhone ve
 * Windows ConsoleKindTests ile aynı durumlar).
 */
class ConsoleKindTest {
    /** Keşif yanıtındaki system-version'dan hedef (chiaki_discovery_host_system_version_target ile aynı eşleme). */
    @Test
    fun ps4TargetFollowsSystemVersion() {
        assertEquals(ConsoleTarget.PS4_9, ConsoleTarget.from(ConsoleKind.PS4, "07020001"))  // 7.02
        assertEquals(ConsoleTarget.PS4_9, ConsoleTarget.from(ConsoleKind.PS4, "07550001"))  // 7.55
        assertEquals(ConsoleTarget.PS4_10, ConsoleTarget.from(ConsoleKind.PS4, "08000001")) // 8.00
        assertEquals(ConsoleTarget.PS4_10, ConsoleTarget.from(ConsoleKind.PS4, "08520001")) // 8.52
        assertEquals(ConsoleTarget.PS4_10, ConsoleTarget.from(ConsoleKind.PS4, "12020001")) // 12.02
        assertEquals(ConsoleTarget.PS4_8, ConsoleTarget.from(ConsoleKind.PS4, "06720001"))  // 6.72
        assertEquals(ConsoleTarget.PS4_10, ConsoleTarget.from(ConsoleKind.PS4, null))
        assertEquals(ConsoleTarget.PS4_10, ConsoleTarget.from(ConsoleKind.PS4, "abc"))
    }

    /** PS5 (sürümü ne olursa olsun) uygulamanın hep kullandığı hedefte kalır. */
    @Test
    fun ps5AlwaysUsesTheSameTarget() {
        assertEquals(ConsoleTarget.PS5_1, ConsoleTarget.from(ConsoleKind.PS5, "08050001"))
        assertEquals(ConsoleTarget.PS5_1, ConsoleTarget.from(ConsoleKind.PS5, "10400001"))
        assertEquals(ConsoleTarget.PS5_1, ConsoleTarget.from(ConsoleKind.PS5, null))
    }

    @Test
    fun targetsMatchChiakiAndMapToKinds() {
        assertEquals(800, ConsoleTarget.PS4_8)
        assertEquals(900, ConsoleTarget.PS4_9)
        assertEquals(1000, ConsoleTarget.PS4_10)
        assertEquals(1_000_100, ConsoleTarget.PS5_1)
        assertEquals(ConsoleKind.PS4, ConsoleTarget.kindOf(ConsoleTarget.PS4_9))
        assertEquals(ConsoleKind.PS5, ConsoleTarget.kindOf(ConsoleTarget.PS5_1))
        assertEquals(1, ConsoleKind.nativeMask(listOf(ConsoleKind.PS5)))
        assertEquals(2, ConsoleKind.nativeMask(listOf(ConsoleKind.PS4)))
        assertEquals(3, ConsoleKind.nativeMask(ConsoleKind.ALL))
    }

    /** Yerel kütüphanenin keşif satırı: yedinci alan tür (5/4), sekizinci sistem sürümü; eski biçimde yok (PS5). */
    @Test
    fun discoveryLineCarriesKindAndVersion() {
        val ps4 = ConsoleDiscovery.parseLine("192.168.1.30\tPS4-123\t1\t\t\taabbccddeeff\t4\t07020001")!!
        assertEquals(ConsoleKind.PS4, ps4.kind)
        assertEquals(ConsoleTarget.PS4_9, ps4.target)
        val ps5 = ConsoleDiscovery.parseLine("192.168.1.20\tPS5-123\t1\t\t\t1c98c1aabbcc\t5\t08050001")!!
        assertEquals(ConsoleKind.PS5, ps5.kind)
        assertEquals(ConsoleTarget.PS5_1, ps5.target)
        val old = ConsoleDiscovery.parseLine("192.168.1.20\tPS5-123\t1")!!
        assertNull(old.target)
        assertEquals(ConsoleKind.PS5, old.kind)
    }

    /** PS4 desteğinden önceki kayıt (hedefsiz) PS5'tir; saklanan eski JSON aynen okunur. */
    @Test
    fun oldRecordIsAPs5() {
        val old = """{"host":"192.168.1.20","name":"PS5-A","registKey":"MDEyM2FiY2Q=","morning":"BwcHBwcHBwcHBwcHBwcHBw=="}"""
        val console = RegisteredConsole.fromJson(old)!!
        assertNull(console.target)
        assertEquals(ConsoleKind.PS5, console.kind)
        assertEquals(ConsoleTarget.PS5_1, console.consoleTarget)
        assertFalse(console.toJson().contains("target"))
    }

    /** PS4 kaydı hedefini taşır; adres değişince ya da ad güncellenince hedef korunur. */
    @Test
    fun ps4RecordKeepsItsTarget() {
        val ps4 = RegisteredConsole("192.168.1.30", "PS4-123", "0123abcd".toByteArray(), ByteArray(16) { 7 }, "AABBCCDDEEFF",
            ConsoleTarget.PS4_10)
        assertEquals(ConsoleKind.PS4, ps4.kind)
        assertEquals(ConsoleTarget.PS4_10, ps4.withHost("192.168.1.31").target)
        val moved = ConsoleInfo("192.168.1.31", "Salon PS4", true, hostId = "AABBCCDDEEFF", target = ConsoleTarget.PS4_10)
        val updated = ConsoleIdentity.updated(ps4, moved)!!
        assertEquals(ConsoleTarget.PS4_10, updated.target)
        assertEquals("PS4 yeni adreste bulundu: 192.168.1.30 → 192.168.1.31 (host-id ile); PS4'ün adı değişmiş: PS4-123 → Salon PS4",
            ConsoleIdentity.changeLine(ps4, updated))
        val roundTrip = RegisteredConsole.fromJson(ps4.toJson())!!
        assertEquals(ConsoleTarget.PS4_10, roundTrip.target)
        assertEquals(ConsoleKind.PS4, roundTrip.kind)
    }

    /** Türü farklı yanıt kayıtlı konsol sayılmaz (kimliksiz eski kayıtta aynı adlı PS5 ile PS4 karışmaz). */
    @Test
    fun otherKindIsNotTheRegisteredConsole() {
        val ps5 = RegisteredConsole("192.168.1.20", "Salon", ByteArray(0), ByteArray(0))
        val ps4Reply = ConsoleInfo("192.168.1.20", "Salon", true, target = ConsoleTarget.PS4_10)
        val ps5Reply = ConsoleInfo("192.168.1.20", "Salon", true, target = ConsoleTarget.PS5_1)
        assertFalse(ConsoleIdentity.isRegistered(ps4Reply, ps5))
        assertTrue(ConsoleIdentity.isRegistered(ps5Reply, ps5))
        assertEquals(ps5Reply, ConsoleIdentity.pickMoved(listOf(ps4Reply, ps5Reply), ps5))
    }

    /** Kayıtlı PS4 yalnız PS4 yanıtıyla bulunur. */
    @Test
    fun finderFindsOnlyTheRegisteredKind() {
        val ps4 = RegisteredConsole("192.168.1.30", "PS4-123", ByteArray(0), ByteArray(0), "AABBCCDDEEFF", ConsoleTarget.PS4_9)
        val other = ConsoleInfo("192.168.1.30", "PS4-123", true, target = ConsoleTarget.PS5_1)
        val mine = ConsoleInfo("192.168.1.30", "PS4-123", true, hostId = "AABBCCDDEEFF", target = ConsoleTarget.PS4_10)
        assertNull(ConsoleFinder(ps4, { listOf(other) }, {}).locate(sweep = false).info)
        assertEquals(mine, ConsoleFinder(ps4, { listOf(mine) }, {}).locate(sweep = false).info)
    }

    /** Durum metinleri kayıtlı konsolun adıyla: PS4'te ad ve Türkçe ekleri uyarlanır, PS5'te metin değişmez (#1648). */
    @Test
    fun statusTextsNameTheRegisteredKind() {
        val text = "PS5'e bağlanılıyor… PS5'in açık olduğundan emin ol, PS5'i yeniden başlat; PS5'teki ayar."
        assertEquals(text, ConsoleKind.PS5.named(text))
        assertEquals("PS4'e bağlanılıyor… PS4'ün açık olduğundan emin ol, PS4'ü yeniden başlat; PS4'teki ayar.",
            ConsoleKind.PS4.named(text))
        assertEquals("Can't reach the PS4. It will reconnect when the PS4 is back.",
            ConsoleKind.PS4.named("Can't reach the PS5. It will reconnect when the PS5 is back."))
    }
}
