// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * #1385: hazır alanın kenarından taşan yazı yarım çevrilmez. GTA 6 haritasının görev kartı mesaj alanına taşınca açıklamanın
 * kesik satırları ("motel room.", "cklace as") tek başına çevrilip açıklamanın ortasına küçük örtülerle biniyordu; yardım
 * alanı Hikâye listesinin yalnız ilk satırlarını çeviriyordu. Ortak deneme dosyası fixtures/preset-edge.json
 * (core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac PresetEdgeTests.swift ve Windows PresetEdgeTests.cs aynı dosyayı okur).
 */
class PresetEdgeTest {
    private val root = JSONObject(Fixtures.text("preset-edge.json"))
    private val messages = GameAreaPresets.areas("GTA 6").first { it.id == GameAreaPresets.PHONE_ID }
    private val help = GameAreaPresets.areas("GTA 6").first { it.id == GameAreaPresets.HELP_ID }

    private fun objects(array: JSONArray) = (0 until array.length()).map { array.getJSONObject(it) }

    private fun line(item: JSONObject): TextLine {
        val b = item.getJSONArray("box")
        return TextLine(item.getString("text"), TextBox(b.getDouble(0), b.getDouble(1), b.getDouble(2), b.getDouble(3)))
    }

    @Test
    fun cutParagraphAtTheMessagesEdge() {
        for (vector in objects(root.getJSONArray("messages"))) {
            val name = vector.getString("name")
            val items = objects(vector.getJSONArray("lines"))
            val lines = items.map(::line)
            assertEquals(name, items.map { it.getBoolean("cut") }, RegionWatcher.presetCut(lines, messages.region).toList())
            val candidate = RegionWatcher.candidate(Reading(lines), messages.region, styled = true, kind = ScreenTextKind.PHONE)
            val joined = candidate.paragraphs.joinToString(" ")
            for (item in items) {
                assertEquals("$name: ${item.getString("text")} in $joined", !item.getBoolean("cut"), joined.contains(item.getString("text")))
            }
        }
    }

    @Test
    fun listRunningOutOfTheHelpArea() {
        for (vector in objects(root.getJSONArray("help"))) {
            val name = vector.getString("name")
            val lines = objects(vector.getJSONArray("lines")).map(::line)
            val list = vector.getBoolean("list")
            assertEquals(name, list, RegionWatcher.listCutAtAreaBottom(lines, help.region))
            val candidate = RegionWatcher.candidate(Reading(lines), help.region, styled = true, kind = ScreenTextKind.HELP)
            assertEquals(name, list, candidate.paragraphs.isEmpty())
        }
    }

    private class Recorder : RegionSender {
        val sent = mutableListOf<Pair<String, String>>()
        override fun sendRegion(id: String, text: String, box: TextBox?, lineHeight: Double?) { sent.add(id to text) }
        override fun clearRegions() {}
    }

    /**
     * Bütün izleyiciden geçen okuma: Android'de #1391'in kesik parça süzgeci hazır alanın okumasını süzüyor ama süzülmemiş
     * okuma çevriliyordu (beta.111, "cklace olarak"). Kartın kesik satırları TV'ye gitmez, alanın kendi yazısı gider.
     */
    @Test
    fun messagesAreaNeverSendsTheCutCardLines() {
        val lines = objects(objects(root.getJSONArray("messages"))[0].getJSONArray("lines")).map(::line)
        val recorder = Recorder()
        val watcher = RegionWatcher({ Reading(lines) }, { "TR: $it" }, recorder)
        val width = 320
        val height = 180
        // Koyu panelde açık yazı çizgileri: hazır alan ancak arayüz kutusunda okunur ([UiPanel.hasText]).
        val panel = GrayFrame(ByteArray(width * height) { index ->
            val x = index % width
            val y = index / width
            (if (x in 20 until 260 && (y in 30 until 52 || y in 70 until 92) && x % 9 < 3) 240 else 28).toByte()
        }, width, height)
        val crop = RegionWatcher.Crop(Unit, ByteArray(RegionSignature.WIDTH * RegionSignature.HEIGHT) { 1 }, panel)
        repeat(3) { watcher.pass(setOf(messages.id), listOf(messages to crop)) }
        val shown = recorder.sent.filter { it.first == messages.id }.joinToString(" ") { it.second }
        assertTrue(shown, shown.contains("CENTER"))
        assertFalse(shown, shown.contains("motel room"))
        assertFalse(shown, shown.contains("cklace"))
    }
}
