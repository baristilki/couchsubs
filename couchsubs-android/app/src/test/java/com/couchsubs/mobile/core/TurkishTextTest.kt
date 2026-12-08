// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import java.util.Collections
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Ekranda zaten Türkçe olan satır çevrilmez (#289; Windows: TurkishTextTests.cs, Mac/iPhone: TurkishTextTests.swift). */
class TurkishTextTest {
    private class Sender : SubtitleSender {
        val sent: MutableList<String> = Collections.synchronizedList(mutableListOf())
        override fun sendSubtitle(text: String, durationMs: Int, box: TextBox?, replaces: Boolean) { sent.add(text) }
        override fun clear() {}
    }

    private class Regions : RegionSender {
        val sent = mutableListOf<String>()
        override fun sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) { sent.add(text) }
        override fun clearRegions() {}
    }

    @Test fun turkishLinesAreSure() {
        for (text in listOf("Daha Sonra Güncelle", "Sistem Yazillml Güncellem€", "Lütfen bekleyin.", "Ekran görüntüsü kaydedildi",
            "Yardımcı\nolabilir miyim, efendim?", "Merchant: Yardımcı olabilir miyim, efendim?")) {
            assertTrue(text, TurkishText.isSure(text))
        }
    }

    @Test fun otherLinesAreNotSure() {
        for (text in listOf("Atatürk said we must defend the city.", "Herr Müller wants the system back online.",
            "Play Grand Theft Auto V's Story Mode.", "Kurulum sirasmda PS5 sisteminizi kapatmayn.")) {
            assertFalse(text, TurkishText.isSure(text))
        }
    }

    /** Satırı üç kare okutur, çeviriler bitene kadar bekler; motora gidenleri ve TV'ye gidenleri döndürür. */
    private fun run(line: String, skipsTurkish: Boolean = true): Pair<List<String>, List<String>> {
        val requested = Collections.synchronizedList(mutableListOf<String>())
        val sender = Sender()
        val executor = Executors.newSingleThreadExecutor()
        var now = 0L
        val pipeline = SubtitlePipeline({ requested.add(it); "TR: $it" }, sender, { now }, executor)
        pipeline.skipsTurkish = skipsTurkish
        repeat(3) {
            pipeline.process(Reading.fromText(line), CropRegion().box)
            now += 100
        }
        executor.shutdown()
        assertTrue(executor.awaitTermination(30, TimeUnit.SECONDS))
        return requested.toList() to sender.sent.toList()
    }

    @Test fun turkishLineIsNotSentToTheEngine() {
        val (requested, sent) = run("Daha Sonra Güncelle")
        assertEquals(emptyList<String>(), requested)
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun englishLineWithTurkishNameIsTranslated() {
        val (requested, sent) = run("Atatürk said no.")
        assertEquals(listOf("Atatürk said no."), requested)
        assertEquals(listOf("TR: Atatürk said no."), sent)
    }

    @Test fun otherTargetLanguageTranslatesTurkish() {
        val (requested, _) = run("Daha Sonra Güncelle", skipsTurkish = false)
        assertEquals(listOf("Daha Sonra Güncelle"), requested)
    }

    private fun area(
        text: String,
        skipsTurkish: Boolean = true,
        translate: (String) -> String = { "TR: $it" },
    ): Pair<List<String>, List<String>> {
        val calls = mutableListOf<String>()
        val regions = Regions()
        var now = 0L
        val watcher = RegionWatcher({ Reading.fromText(text) }, { calls.add(it); translate(it) }, regions, clock = { now })
        watcher.skipsTurkish = skipsTurkish
        val area = ExtraArea(id = "q", name = "Görev", region = ExtraAreaPreset.QUEST.region)
        repeat(3) {
            watcher.offer(listOf(area), { RegionWatcher.Crop(Unit, ByteArray(RegionSignature.WIDTH * RegionSignature.HEIGHT) { 10 }) }) { it.run() }
            now += 1000
        }
        return calls to regions.sent
    }

    @Test fun turkishAreaTextIsNotTranslated() {
        val (calls, sent) = area("Sistem Yazillml Güncellem€")
        assertEquals(emptyList<String>(), calls)
        assertTrue(sent.all { it.isEmpty() })
    }

    /**
     * PS5'in Türkçe menüsü (#1443): ortak deneme dosyası turkish-menu.json (Windows TurkishTextTests.cs, Mac/iPhone
     * TurkishTextTests.swift). Harfleri düzleşmiş Türkçe satır Türkçe sayılır, İngilizce satır sayılmaz; çeviri Türkçe
     * harfler düzleştirilerek aslıyla karşılaştırılır; tek başına okunmuş kısa kırıntı çizilmez.
     */
    @Test fun sharedTurkishMenuCases() {
        val root = JSONObject(Fixtures.text("turkish-menu.json"))
        fun strings(name: String) = root.getJSONArray(name).let { array -> (0 until array.length()).map { array.getString(it) } }
        fun pairs(name: String) = root.getJSONArray(name).let { array ->
            (0 until array.length()).map { (array.get(it) as JSONArray).let { pair -> pair.getString(0) to pair.getString(1) } }
        }
        for (text in strings("turkish")) assertTrue(text, TurkishText.looksTurkish(text))
        for (text in strings("english")) assertFalse(text, TurkishText.looksTurkish(text))
        for ((source, translation) in pairs("unchanged")) assertTrue(source, TurkishText.isUnchanged(source, translation))
        for ((source, translation) in pairs("changed")) assertFalse(source, TurkishText.isUnchanged(source, translation))
        for (text in strings("stray")) assertTrue(text, StrayWord.isStray(text))
        for (text in strings("notStray")) assertFalse(text, StrayWord.isStray(text))
    }

    /**
     * Konsolun Türkçe arayüzü (#1576): ortak deneme dosyası console-screen.json (Windows TurkishTextTests.cs, Mac/iPhone
     * TurkishTextTests.swift). PS5'in Türkçe ana ekranı, oyun kartı ve ayarlarında Türkçe arayüz satırı en az iki; oyunun
     * ekranında (PS5'in oyun sırasındaki Türkçe bildirimleriyle de) ve İngilizce ana ekranda ikiden az.
     */
    @Test fun sharedConsoleScreenCases() {
        val root = JSONObject(Fixtures.text("console-screen.json"))
        fun screens(name: String) = root.getJSONArray(name).let { array -> (0 until array.length()).map { array.getJSONObject(it) } }
        fun lines(screen: JSONObject): Int = screen.getJSONArray("areas").let { areas ->
            (0 until areas.length()).sumOf { index ->
                val area = areas.getJSONArray(index)
                TurkishText.consoleLines((0 until area.length()).map { area.getString(it) })
            }
        }
        for (screen in screens("console")) {
            assertTrue(screen.getString("name"), lines(screen) >= TurkishText.CONSOLE_SCREEN_LINES)
        }
        for (screen in screens("game")) {
            assertTrue(screen.getString("name"), lines(screen) < TurkishText.CONSOLE_SCREEN_LINES)
        }
    }

    /** Alan alan gönderilen yazılar. */
    private class AreaRegions : RegionSender {
        val sent: MutableList<Pair<String, String>> = Collections.synchronizedList(mutableListOf())
        override fun sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) { sent.add(id to text) }
        override fun clearRegions() {}
    }

    private fun at(text: String, left: Double, top: Double, right: Double, bottom: Double) =
        TextLine(text, TextBox(left, top, right, bottom))

    /** Alanların bir turu: kırpıntı alanın bölgesini taşır (okuyucu satırları ona göre verir); iz her turda [shade]. */
    private fun pass(watcher: RegionWatcher, areas: List<ExtraArea>, shade: Byte) {
        watcher.offer(areas, { region ->
            RegionWatcher.Crop(region, ByteArray(RegionSignature.WIDTH * RegionSignature.HEIGHT) { shade })
        }) { it.run() }
    }

    /**
     * Konsolun Türkçe arayüzü (#1576, Windows beta.120 günlüğü 09:18:28): PS5'in Türkçe ana ekranında oyun kartlarının
     * İngilizce logoları ("share factory", "PLAYROOM") ayrı alandan okunup çevriliyor, ikiz kutuları ana ekranın öğelerini
     * örtüyordu. Ekranda Türkçe arayüz satırları ("Oyunlar", "Tek Oyunculu", "Kaldığınız yerden devam edin") görülünce
     * önceden çizilen kutu kalkar, logolar çevrilmez; oyuna dönünce ekran yazısı yeniden çevrilir. Mac/iPhone ve Windows aynı.
     */
    @Test fun turkishConsoleScreenIsNotTranslatedAndClearsDrawnBoxes() {
        val calls = Collections.synchronizedList(mutableListOf<String>())
        val regions = AreaRegions()
        var now = 0L
        val tiles = ExtraArea(id = "auto-1", name = "Screen text", region = CropRegion(top = 0.4, bottom = 0.6, left = 0.0, right = 0.5))
        val tabs = ExtraArea(id = "auto-2", name = "Screen text", region = CropRegion(top = 0.0, bottom = 0.1, left = 0.0, right = 0.25))
        val card = ExtraArea(id = "auto-3", name = "Screen text", region = CropRegion(top = 0.7, bottom = 0.9, left = 0.0, right = 0.75))
        val hint = ExtraArea(id = "auto-4", name = "Screen text", region = CropRegion(top = 0.1, bottom = 0.3, left = 0.0, right = 0.9))
        val lines = mapOf(
            tiles.region to listOf(at("share factory", 0.05, 0.3, 0.45, 0.5), at("PLAYROOM", 0.55, 0.3, 0.95, 0.5)),
            tabs.region to listOf(at("Oyunlar", 0.1, 0.2, 0.9, 0.3)),
            card.region to listOf(at("Tek Oyunculu", 0.05, 0.1, 0.5, 0.3), at("Kaldiölrmz yerden devam edin", 0.05, 0.6, 0.9, 0.8)),
            hint.region to listOf(at("Use the notebook to set your next destination.", 0.1, 0.2, 0.9, 0.3)),
        )
        val watcher = RegionWatcher({ crop -> Reading(lines[crop.pixels as CropRegion] ?: emptyList()) },
            { calls.add(it); "TR: $it" }, regions, clock = { now })
        fun round(areas: List<ExtraArea>, shade: Byte, times: Int) = repeat(times) {
            pass(watcher, areas, shade)
            now += 1000
        }
        // Logo alanı Türkçe satırlardan önce okundu: çevrilip çizildi (bugünkü davranış).
        round(listOf(tiles), 10, 2)
        assertTrue(calls.isNotEmpty())
        assertTrue(regions.sent.any { it.first == "auto-1" && it.second.isNotEmpty() })
        val before = calls.size
        // Türkçe ana ekranın satırları da okununca ekran konsolun arayüzüdür: logo kutusu kalkar, hiçbir yazı çevrilmez.
        round(listOf(tiles, tabs, card), 20, 3)
        assertTrue(watcher.consoleScreen)
        assertEquals(before, calls.size)
        assertEquals("", regions.sent.last { it.first == "auto-1" }.second)
        assertFalse(regions.sent.any { it.first != "auto-1" && it.second.isNotEmpty() })
        // Oyuna dönüldü: Türkçe arayüz satırları gitti, oyunun ipucu yeniden çevrilir (çizimi ekran kilidine kalır).
        round(listOf(hint), 30, 2)
        assertFalse(watcher.consoleScreen)
        assertEquals("Use the notebook to set your next destination.", calls.last())
    }

    /**
     * PS5'in oyun sırasındaki Türkçe bildirimi ("…, Uzaktan Oynama'yı kullanarak bağlandı.") oyunun ekran yazısını
     * durdurmaz (#1576).
     */
    @Test fun consoleNoticeInGameDoesNotStopScreenText() {
        val calls = Collections.synchronizedList(mutableListOf<String>())
        var now = 0L
        val notice = ExtraArea(id = "auto-1", name = "Screen text", region = CropRegion(top = 0.0, bottom = 0.2, left = 0.5, right = 1.0))
        val menu = ExtraArea(id = "auto-2", name = "Screen text", region = CropRegion(top = 0.4, bottom = 0.8, left = 0.0, right = 0.25))
        val lines = mapOf(
            notice.region to listOf(at("Arda Çelikkaya gtasever,", 0.05, 0.1, 0.9, 0.4),
                at("Uzaktan Oynama'yı kullanarak bağlandı.", 0.05, 0.5, 0.9, 0.8)),
            menu.region to listOf(at("Restart Mission", 0.1, 0.2, 0.9, 0.3)),
        )
        val watcher = RegionWatcher({ crop -> Reading(lines[crop.pixels as CropRegion] ?: emptyList()) },
            { calls.add(it); "TR: $it" }, AreaRegions(), clock = { now })
        repeat(2) {
            pass(watcher, listOf(notice, menu), 10)
            now += 1000
        }
        assertFalse(watcher.consoleScreen)
        assertTrue(calls.contains("Restart Mission"))
    }

    /** PS5'in Türkçe menüsü Türkçe harfleri düzleşmiş okunur: zaten Türkçedir, motora gitmez, yanına çizilmez (#1443). */
    @Test fun foldedTurkishMenuIsNotTranslated() {
        val (calls, sent) = area("Yeni ayllk oyunlarl kesfedin")
        assertEquals(emptyList<String>(), calls)
        assertTrue(sent.all { it.isEmpty() })
    }

    /** Motor düzleşmiş Türkçeyi Türkçe harflerle döndürse de ("Bos alan" → "Boş alan") çeviri aslıyla aynıdır (#1443). */
    @Test fun translationThatOnlyRestoresTurkishLettersIsNotShown() {
        val (_, sent) = area("Bos alan", skipsTurkish = false) { "Boş alan" }
        assertTrue(sent.all { it.isEmpty() })
    }

    /** Tek başına okunmuş anlamsız kırıntı ("gund") motora gitmez, çizilmez; kısa İngilizce etiket çevrilir (#1443). */
    @Test fun strayCrumbIsNotTranslatedButShortWordIs() {
        val (calls, sent) = area("gund")
        assertEquals(emptyList<String>(), calls)
        assertTrue(sent.all { it.isEmpty() })
        assertEquals(listOf("Ammo"), area("Ammo").first)
    }

    @Test fun englishAreaTextWithTurkishNameIsTranslated() {
        val (calls, sent) = area("Atatürk said no.")
        assertEquals(listOf("Atatürk said no."), calls)
        assertEquals(listOf("TR: Atatürk said no."), sent)
    }
}
