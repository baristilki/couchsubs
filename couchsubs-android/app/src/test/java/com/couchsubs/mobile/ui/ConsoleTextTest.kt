// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.ui

import com.couchsubs.mobile.R
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Konsol Xbox seçiliyken ana ekran, tur, telefon altyazı ekranı ve bildirim metinleri "PS5" demez; PS5 seçiliyken
 * metinler değişmez (#1470). Türkçe ve İngilizce.
 */
class ConsoleTextTest {
    private fun strings(folder: String): Map<String, String> {
        val file = listOf("src/main/res/$folder/strings.xml", "app/src/main/res/$folder/strings.xml").map(::File).first { it.exists() }
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("string")
        return (0 until nodes.length).associate { i ->
            val node = nodes.item(i)
            node.attributes.getNamedItem("name").nodeValue to node.textContent.replace("\\'", "'")
        }
    }

    /** Kaynak kimliği → strings.xml adı (birim testinde Resources yok). */
    private val names = mapOf(
        R.string.main_ready_body to "main_ready_body", R.string.main_ready_body_xbox to "main_ready_body_xbox",
        R.string.tour1_body to "tour1_body", R.string.tour1_body_xbox to "tour1_body_xbox",
        R.string.main_unpaired to "main_unpaired", R.string.main_unpaired_xbox to "main_unpaired_xbox",
        R.string.main_unpaired_note to "main_unpaired_note", R.string.main_unpaired_note_xbox to "main_unpaired_note_xbox",
        R.string.main_pair_button to "main_pair_button", R.string.perde_choose_xbox to "perde_choose_xbox",
        R.string.screen_no_picture to "screen_no_picture", R.string.screen_no_picture_xbox to "screen_no_picture_xbox",
        R.string.subtitle_connected to "subtitle_connected", R.string.subtitle_connected_xbox to "subtitle_connected_xbox",
        R.string.connection_lost_title to "connection_lost_title", R.string.connection_lost_title_xbox to "connection_lost_title_xbox",
    )

    private val texts: List<(Boolean) -> Int> = listOf(
        ConsoleText::readyBody, ConsoleText::tourStart, ConsoleText::unpaired, ConsoleText::unpairedNote,
        ConsoleText::pairButton, ConsoleText::screenNoPicture, ConsoleText::connected, ConsoleText::connectionLost,
    )

    @Test
    fun xboxTextsNameTheXboxAndPs5TextsStay() {
        for (folder in listOf("values", "values-en")) {
            val s = strings(folder)
            for (pick in texts) {
                val xbox = s.getValue(names.getValue(pick(true)))
                val ps5 = s.getValue(names.getValue(pick(false)))
                assertTrue("$folder: $xbox", xbox.contains("Xbox"))
                assertFalse("$folder: $xbox", xbox.contains("PS5"))
                assertTrue("$folder: $ps5", ps5.contains("PS5"))
                assertFalse("$folder: $ps5", ps5.contains("Xbox"))
            }
        }
    }

    @Test
    fun readyBodyMatchesIssue() {
        assertEquals("Xbox'ta oyunu aç, sonra başlat.", strings("values").getValue("main_ready_body_xbox"))
        assertEquals("PS5'te oyunu aç, sonra başlat.", strings("values").getValue("main_ready_body"))
        assertEquals("Open the game on your Xbox, then start.", strings("values-en").getValue("main_ready_body_xbox"))
    }
}
