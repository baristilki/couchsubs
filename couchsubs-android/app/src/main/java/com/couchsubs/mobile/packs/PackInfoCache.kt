// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.packs

import com.couchsubs.mobile.core.GamePackLibrary
import java.io.File

/**
 * Kurulu paketlerin listesi (kimlik, başlık, satır sayısı) için önbellek. Paket ekranı ve ana ekrandaki kapak yığını
 * her açılışta yeni bir kitaplık kurup bütün paketleri baştan çözüyordu: zayıf telefonda (687 bin satırlık GTA 6
 * paketiyle) Ayarlar'dan paketlere her dönüşte uzun süre "Paketler yükleniyor…" kalıyor, paketler yeniden iniyor
 * sanılıyordu (#1465); çeviri sürerken ikinci bir kitaplık da bellekte açılıyordu (#1282). Liste artık yalnız paket
 * dosyaları değişince (inen, silinen, içe aktarılan paket) yeniden okunur; iPhone'da da liste bir kez okunup tutulur.
 *
 * [directories]: indirilen ve içe aktarılan paketlerin klasörleri. Uygulamayla gelen paketler sürüm içinde değişmez.
 */
class PackInfoCache(private val directories: () -> List<File>) {
    private val lock = Any()
    private var key: List<String>? = null
    private var infos: List<GamePackLibrary.Info> = emptyList()

    /** Listeyi kaç kez baştan okuduğu (testler ve günlük için). */
    var loads = 0
        private set

    /**
     * Klasörler son okumadan beri değişmediyse önbellekteki liste, değiştiyse [load] ile okunan yeni liste. Aynı anda
     * iki ekran isterse ikincisi birincinin okumasını bekler (iki kitaplık birden belleğe alınmaz).
     */
    fun get(load: () -> List<GamePackLibrary.Info>): List<GamePackLibrary.Info> = synchronized(lock) {
        val current = fingerprint(directories())
        if (current == key) return infos
        val fresh = load()
        infos = fresh
        key = current
        loads++
        fresh
    }

    /** Bir sonraki istek listeyi yeniden okusun (paket ayarlardan silinince ya da içe aktarılınca). */
    fun invalidate() = synchronized(lock) { key = null }

    companion object {
        /** Paket dosyalarının adı, boyutu ve değişme zamanı; dosya inince, silinince ya da yerine yenisi konunca değişir. */
        fun fingerprint(directories: List<File>): List<String> = directories.flatMap { directory ->
            directory.listFiles()?.filter { it.isFile && GamePackLibrary.isPackFile(it.name) }
                ?.map { "${directory.path}/${it.name}:${it.length()}:${it.lastModified()}" }.orEmpty()
        }.sorted()
    }
}
