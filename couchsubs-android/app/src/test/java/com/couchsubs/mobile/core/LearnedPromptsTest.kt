// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/**
 * Tuş ipucu sayılmış yazının simgesiz okunuşu da çevrilmez (GitHub #1576). Ortak deneme dosyası
 * fixtures/learned-prompts.json (core/Tests/CouchSubsCoreTests/Fixtures kopyası; Mac LearnedPromptsTests.swift ve Windows
 * LearnedPromptsTests.cs aynı dosyayı okur).
 */
class LearnedPromptsTest {
    @Test fun sharedVectors() {
        val cases = JSONObject(Fixtures.text("learned-prompts.json")).getJSONArray("cases")
        assertTrue(cases.length() > 0)
        for (i in 0 until cases.length()) {
            val item = cases.getJSONObject(i)
            val memory = LearnedPrompts()
            val steps = item.getJSONArray("steps")
            for (k in 0 until steps.length()) {
                val step = steps.getJSONObject(k)
                val text = step.getString("text")
                assertEquals("${item.getString("name")}: $text", step.getBoolean("drops"), memory.drops(text))
            }
        }
    }

    /** Tek okumada ipucu atılınca aynı okumadaki kesik sözcük/simge kırıntısı da atılır (#1677). */
    @Test fun sharedReadings() {
        val readings = JSONObject(Fixtures.text("learned-prompts.json")).getJSONArray("readings")
        assertTrue(readings.length() > 0)
        for (i in 0 until readings.length()) {
            val item = readings.getJSONObject(i)
            val lines = item.getJSONArray("lines").let { a -> (0 until a.length()).map { TextLine(a.getString(it)) } }
            val kept = item.getJSONArray("kept").let { a -> (0 until a.length()).map { a.getString(it) } }
            val result = LearnedPrompts().filter(Reading(lines))
            assertEquals(item.getString("name"), kept, result.lines.map { it.text })
        }
    }

    /** Okumada simgesi bulunmuş satır kalır; ipucu atılır, sonraki karede simgesiz okunuşu da atılır. */
    @Test fun filterRemembersAcrossReadings() {
        val memory = LearnedPrompts()
        val first = memory.filter(Reading(listOf(TextLine("(8) Investigate"), TextLine("We should go."))))
        assertEquals(listOf("We should go."), first.lines.map { it.text })
        assertEquals(emptyList<String>(), memory.removed)
        val second = memory.filter(Reading(listOf(TextLine("Investigate"), TextLine("Fine."))))
        assertEquals(listOf("Fine."), second.lines.map { it.text })
        assertEquals(listOf("Investigate"), memory.removed)
    }

    @Test fun oneEdit() {
        assertTrue(LearnedPrompts.oneEdit("equp", "equip"))
        assertTrue(LearnedPrompts.oneEdit("equip", "equip"))
        assertTrue(LearnedPrompts.oneEdit("rotote", "rotate"))
        assertFalse(LearnedPrompts.oneEdit("eqp", "equip"))
        assertFalse(LearnedPrompts.oneEdit("switch", "select"))
    }
}
