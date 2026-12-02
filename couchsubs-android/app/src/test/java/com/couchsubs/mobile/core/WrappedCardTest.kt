// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * #1555, #1385: kısa satırlara sarılmış cümle (GTA 6 haritasının dar kartı, başlığı okunmamış) tek paragraf çevrilir; menü
 * sütunu ve tuş etiketleri satır satır kalır. Ortak deneme dosyası fixtures/wrapped-card.json (core/Tests/CouchSubsCoreTests/
 * Fixtures kopyası; Mac WrappedCardTests.swift ve Windows WrappedCardTests.cs aynı dosyayı okur).
 */
class WrappedCardTest {
    private fun objects(array: JSONArray) = (0 until array.length()).map { array.getJSONObject(it) }

    private fun line(item: JSONObject): TextLine {
        val b = item.getJSONArray("box")
        return TextLine(item.getString("text"), TextBox(b.getDouble(0), b.getDouble(1), b.getDouble(2), b.getDouble(3)))
    }

    @Test
    fun wrappedCardLinesStayOneParagraph() {
        for (vector in objects(JSONObject(Fixtures.text("wrapped-card.json")).getJSONArray("cases"))) {
            val name = vector.getString("name")
            val lines = objects(vector.getJSONArray("lines")).map(::line)
            val all = vector.getJSONArray("groups")
            val groups = (0 until all.length()).map { i -> all.getJSONArray(i).let { g -> (0 until g.length()).map { g.getString(it) } } }
            assertEquals(name, vector.getBoolean("wrapped"), RegionWatcher.wrappedRun(lines) != null)
            assertEquals(name, groups, RegionWatcher.autoGroups(lines).map { it.paragraphs })
        }
    }
}
