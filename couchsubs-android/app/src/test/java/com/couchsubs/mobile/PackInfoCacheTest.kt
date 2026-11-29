// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile

import com.couchsubs.mobile.core.GamePackLibrary
import com.couchsubs.mobile.packs.PackInfoCache
import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.file.Files

/** #1465: paket ekranına her dönüşte paketler baştan çözülmez; yalnız paket dosyaları değişince yeniden okunur. */
class PackInfoCacheTest {
    private fun info(id: String) = GamePackLibrary.Info(id, id.uppercase(), 10, false)

    @Test
    fun listIsReadOnceWhilePackFilesStayTheSame() {
        val remote = Files.createTempDirectory("packs-remote").toFile()
        val imported = Files.createTempDirectory("packs-imported").toFile()
        remote.resolve("gta-6.json.gz").writeBytes(ByteArray(100))
        val cache = PackInfoCache { listOf(remote, imported) }
        var reads = 0
        val load = { reads++; listOf(info("gta-6")) }
        repeat(5) { assertEquals(listOf("gta-6"), cache.get(load).map { it.id }) }
        assertEquals(1, reads)
        // Yöneticinin dosyası (packs.state) paket sayılmaz.
        remote.resolve("packs.state").writeText("{}")
        cache.get(load)
        assertEquals(1, reads)
    }

    @Test
    fun newRemovedOrReplacedPackReadsAgain() {
        val remote = Files.createTempDirectory("packs-remote").toFile()
        val gta = remote.resolve("gta-6.json.gz").apply { writeBytes(ByteArray(100)) }
        val cache = PackInfoCache { listOf(remote) }
        var reads = 0
        val load = { reads++; listOf(info("gta-6")) }
        cache.get(load)
        // Yeni sürüm indi (boyut değişti).
        gta.writeBytes(ByteArray(200))
        cache.get(load)
        assertEquals(2, reads)
        // Yeni paket indi.
        remote.resolve("rdr2.json.gz").writeBytes(ByteArray(10))
        cache.get(load)
        assertEquals(3, reads)
        // Paket sunucudan kalktı.
        gta.delete()
        cache.get(load)
        assertEquals(4, reads)
        cache.get(load)
        assertEquals(4, reads)
        // Ayarlardan içe aktarma ya da silme: elle geçersiz kılınır.
        cache.invalidate()
        cache.get(load)
        assertEquals(5, reads)
        assertEquals(5, cache.loads)
    }

    @Test
    fun failedReadIsNotCached() {
        val remote = Files.createTempDirectory("packs-remote").toFile()
        remote.resolve("gta-6.json.gz").writeBytes(ByteArray(100))
        val cache = PackInfoCache { listOf(remote) }
        runCatching { cache.get { throw OutOfMemoryError("test") } }
        var reads = 0
        cache.get { reads++; listOf(info("gta-6")) }
        assertEquals(1, reads)
    }
}
