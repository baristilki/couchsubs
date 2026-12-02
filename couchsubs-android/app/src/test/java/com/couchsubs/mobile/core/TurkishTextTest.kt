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
