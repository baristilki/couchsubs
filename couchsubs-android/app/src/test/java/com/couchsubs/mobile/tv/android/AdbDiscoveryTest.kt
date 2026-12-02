// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.tv.android

import com.couchsubs.mobile.core.Fixtures
import org.json.JSONObject
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import kotlin.concurrent.thread

/**
 * Kablosuz hata ayıklamanın bağlantı portu mDNS ile (#1433): formda yalnız IP yazılınca port TV'nin duyurusundan doldurulur.
 * Ortak deneme dosyası (fixtures/adb-mdns.json) Windows ve Mac/iPhone'la aynı.
 */
class AdbDiscoveryTest {
    private fun hex(text: String) = ByteArray(text.length / 2) { text.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

    @Test
    fun sharedMdnsCases() {
        val fixture = JSONObject(Fixtures.text("adb-mdns.json"))
        assertEquals(fixture.getString("query"), AdbDiscovery.query().joinToString("") { "%02x".format(it) })
        val cases = fixture.getJSONArray("cases")
        for (i in 0 until cases.length()) {
            val item = cases.getJSONObject(i)
            val expected = if (item.isNull("port")) null else item.getInt("port")
            assertEquals(item.getString("name"), expected,
                AdbDiscovery.connectPort(hex(item.getString("packet")), item.getString("source"), item.getString("host")))
        }
    }

    @Test
    fun portIsFilledFromAFakeResponder() {
        // Sahte TV: sorguyu alınca ortak deneme dosyasındaki ilk yanıtı (port 41234) geri yollar.
        val answer = hex(JSONObject(Fixtures.text("adb-mdns.json")).getJSONArray("cases").getJSONObject(0).getString("packet"))
        DatagramSocket(0, InetAddress.getLoopbackAddress()).use { tv ->
            var query = ByteArray(0)
            val responder = thread {
                val packet = DatagramPacket(ByteArray(2048), 2048)
                tv.receive(packet)
                query = packet.data.copyOf(packet.length)
                tv.send(DatagramPacket(answer, answer.size, packet.socketAddress))
            }
            val port = AdbDiscovery.findConnectPort("127.0.0.1", 3000, listOf(InetSocketAddress("127.0.0.1", tv.localPort)))
            responder.join(5000)
            assertEquals(41234, port)
            assertArrayEquals(AdbDiscovery.query(), query)
        }
    }

    @Test
    fun silentNetworkGivesNoPort() {
        DatagramSocket(0, InetAddress.getLoopbackAddress()).use { silent ->
            assertNull(AdbDiscovery.findConnectPort("127.0.0.1", 600, listOf(InetSocketAddress("127.0.0.1", silent.localPort))))
        }
    }

    @Test
    fun missingPortIsFilledOrPairingIsNotWasted() {
        var paired = 0
        // Port formda var: aranmaz.
        assertEquals(AdbMode.PortResolution.Port(46873, true),
            AdbMode.resolvePort(46873, true, discover = { error("aranmamalı") }, pair = { paired++ }))
        // Ağda bulundu: eşleme kurulumda.
        assertEquals(AdbMode.PortResolution.Port(41234, true), AdbMode.resolvePort(0, true, discover = { 41234 }, pair = { paired++ }))
        assertEquals(0, paired)
        // Bulunamadı, kod yok: port istenir.
        assertEquals(AdbMode.PortResolution.NeedPort, AdbMode.resolvePort(0, false, discover = { null }, pair = { paired++ }))
        // Bulunamadı, kod var: yalnız eşlenir, port istenir.
        assertEquals(AdbMode.PortResolution.PairedNeedPort, AdbMode.resolvePort(0, true, discover = { null }, pair = { paired++ }))
        assertEquals(1, paired)
        // Eşlemeden sonra bulundu: kurulum kodsuz.
        val answers = ArrayDeque(listOf<Int?>(null, 41234))
        assertEquals(AdbMode.PortResolution.Port(41234, false),
            AdbMode.resolvePort(0, true, discover = { answers.removeFirst() }, pair = { paired++ }))
    }
}
