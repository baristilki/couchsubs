// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.tv.android

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.SocketTimeoutException

/**
 * Kablosuz hata ayıklamanın bağlantı portunu ağdan bulur (#1433): Android 11+ TV, Kablosuz hata ayıklama açıkken
 * `_adb-tls-connect._tcp.local` hizmetini mDNS ile duyurur. Formda yalnız IP yazılınca port bununla doldurulur. Sorgu hem
 * mDNS grubuna hem doğrudan TV'ye (5353) bu telefonun rastgele portundan gider; RFC 6762 §6.7 gereği yanıt doğrudan bu porta
 * gelir (çok noktaya yayın kilidi gerekmez). Eşleme penceresinin (`_adb-tls-pairing`) portu bağlantı portu sayılmaz.
 * Windows (TvInstall AdbDiscovery) ve Mac/iPhone (CouchSubsCore AdbDiscovery) ile aynı sorgu ve okuma (ortak deneme dosyası
 * adb-mdns.json).
 */
object AdbDiscovery {
    const val SERVICE = "_adb-tls-connect._tcp.local"
    const val DEFAULT_TIMEOUT_MS = 2000L

    /** PTR sorgusu (_adb-tls-connect._tcp.local, IN). */
    fun query(id: Int = 0): ByteArray {
        val packet = java.io.ByteArrayOutputStream()
        packet.write(byteArrayOf((id shr 8 and 0xFF).toByte(), (id and 0xFF).toByte(), 0, 0, 0, 1, 0, 0, 0, 0, 0, 0))
        for (label in SERVICE.split('.')) {
            packet.write(label.length)
            packet.write(label.toByteArray(Charsets.US_ASCII))
        }
        packet.write(byteArrayOf(0, 0, 12, 0, 1))
        return packet.toByteArray()
    }

    /**
     * Yanıttan bu TV'nin bağlantı portu: `_adb-tls-connect` hizmetinin SRV kaydı ve yanıt bu TV'den geldiyse (ya da pakette
     * bu TV'nin A kaydı varsa) o port; yoksa null. Bozuk paket null döner.
     */
    fun connectPort(packet: ByteArray, source: String, host: String): Int? = try {
        read(packet, source, host)
    } catch (_: IndexOutOfBoundsException) {
        null
    }

    private fun read(packet: ByteArray, source: String, host: String): Int? {
        if (packet.size < 12) return null
        fun byte(at: Int) = packet[at].toInt() and 0xFF
        fun word(at: Int) = byte(at) shl 8 or byte(at + 1)
        val questions = word(4)
        val records = word(6) + word(8) + word(10)
        val offset = intArrayOf(12)
        repeat(questions) {
            readName(packet, offset)
            offset[0] += 4
        }
        var port: Int? = null
        var fromTv = source == host
        repeat(records) {
            val name = readName(packet, offset)
            if (offset[0] + 10 > packet.size) return null
            val type = word(offset[0])
            val length = word(offset[0] + 8)
            offset[0] += 10
            if (offset[0] + length > packet.size) return null
            val at = offset[0]
            if (type == 33 && length >= 6 && name.lowercase().endsWith("." + SERVICE.lowercase())) {
                if (port == null) port = word(at + 4)
            } else if (type == 1 && length == 4 && "${byte(at)}.${byte(at + 1)}.${byte(at + 2)}.${byte(at + 3)}" == host) {
                fromTv = true
            }
            offset[0] += length
        }
        return port?.takeIf { fromTv && it > 0 }
    }

    private fun readName(packet: ByteArray, offset: IntArray): String {
        val labels = mutableListOf<String>()
        var position = offset[0]
        var jumped = false
        repeat(64) {
            val length = packet[position].toInt() and 0xFF
            if (length == 0) {
                if (!jumped) offset[0] = position + 1
                return labels.joinToString(".")
            }
            if (length and 0xC0 == 0xC0) {
                if (!jumped) offset[0] = position + 2
                jumped = true
                position = (length and 0x3F) shl 8 or (packet[position + 1].toInt() and 0xFF)
                return@repeat
            }
            if (position + 1 + length > packet.size) throw IndexOutOfBoundsException()
            labels.add(String(packet, position + 1, length, Charsets.US_ASCII))
            position += 1 + length
        }
        throw IndexOutOfBoundsException("ad çok uzun")
    }

    /**
     * TV'nin ([host]) kablosuz hata ayıklama bağlantı portunu mDNS ile arar (bloklar; IO iş parçacığında çağrılır); bulunamazsa
     * null. [targets] testler içindir (sahte yanıtlayıcı); verilmezse mDNS grubu ve TV'nin 5353'ü.
     */
    fun findConnectPort(host: String, timeoutMs: Long = DEFAULT_TIMEOUT_MS, targets: List<InetSocketAddress>? = null): Int? {
        val address = runCatching { InetAddress.getByName(host) }.getOrNull() ?: return null
        val ip = address.hostAddress ?: return null
        val to = targets ?: listOf(InetSocketAddress("224.0.0.251", 5353), InetSocketAddress(address, 5353))
        val query = query()
        DatagramSocket().use { socket ->
            val end = System.currentTimeMillis() + timeoutMs
            var nextSend = 0L
            val buffer = ByteArray(9000)
            while (System.currentTimeMillis() < end) {
                // UDP kaybolabilir: yarım saniyede bir yeniden sorulur.
                if (System.currentTimeMillis() >= nextSend) {
                    for (target in to) runCatching { socket.send(DatagramPacket(query, query.size, target)) }
                    nextSend = System.currentTimeMillis() + 500
                }
                socket.soTimeout = (minOf(nextSend, end) - System.currentTimeMillis()).coerceAtLeast(1).toInt()
                val reply = DatagramPacket(buffer, buffer.size)
                try {
                    socket.receive(reply)
                } catch (_: SocketTimeoutException) {
                    continue
                } catch (_: java.io.IOException) {
                    continue
                }
                val port = connectPort(reply.data.copyOf(reply.length), reply.address.hostAddress ?: "", ip)
                if (port != null) return port
            }
        }
        return null
    }
}
