// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.file.Files
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * "Günlüğü gönder"in "=== çökme özetleri ===" bölümü ve "önceki oturum beklenmedik bitti" satırı (fixtures/crash-section.json,
 * unexpected-end.json; Windows CrashSummariesTests.cs ve Mac/iPhone CrashSummariesTests.swift aynı dosyaları okur).
 */
class CrashSummariesTest {
    private fun date(text: String): Date = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).parse(text)!!

    @Test fun sharedSectionCases() {
        val cases = JSONArray(Fixtures.text("crash-section.json"))
        assertTrue(cases.length() >= 4)
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val items = case.getJSONArray("summaries")
            val summaries = (0 until items.length()).map { j ->
                val s = items.getJSONObject(j)
                CrashSummary(s.getString("name"), date(s.getString("date")), s.getString("text"))
            }
            assertEquals(case.getString("note"), case.getString("expected"),
                CrashSummaries.section(summaries, date(case.getString("now")), case.getInt("maxCount"), case.getInt("maxBytes")))
        }
    }

    @Test fun unexpectedEndLineMatchesOtherPlatforms() {
        val fixture = JSONObject(Fixtures.text("unexpected-end.json"))
        val last = fixture.getJSONObject("lastLine")
        val lines = last.getJSONArray("lines").let { array -> (0 until array.length()).map { array.getString(it) } }
        val found = CrashSummaries.lastLogLine(lines, date(last.getString("before")))!!
        assertEquals(date(last.getString("expectedAt")), found.first)
        assertEquals(last.getString("expectedLine"), found.second)
        assertNull(CrashSummaries.lastLogLine(listOf("satır", "[2026-11-30 12:00:00] sonra"), date("2026-11-30 11:00:00")))
        val cases = fixture.getJSONArray("lines")
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val at = if (case.isNull("lastAt")) null else date(case.getString("lastAt"))
            val line = if (case.isNull("lastLine")) null else case.getString("lastLine")
            assertEquals(case.getString("expected"), CrashSummaries.unexpectedEndLine(date(case.getString("started")), at, line))
        }
    }

    @Test fun bigSummaryStaysUnderLimit() {
        val text = (1..20_000).joinToString("\n") { "satır $it çökme ayrıntısı" }
        val clipped = CrashSummaries.clip(text, CrashSummaries.MAX_BYTES)
        assertTrue(clipped.toByteArray(Charsets.UTF_8).size <= CrashSummaries.MAX_BYTES)
        assertTrue(clipped.startsWith("satır 1 çökme"))
        assertTrue(clipped.endsWith("satır 20000 çökme ayrıntısı"))
        assertTrue(clipped.contains("satır atlandı"))
    }

    @Test fun savesKeepsNewestAndCombinesAtTheEnd() {
        val folder = Files.createTempDirectory("cokme").toFile()
        try {
            val now = System.currentTimeMillis()
            for (i in 0 until 12) CrashSummaries.save(folder, "özet $i", "deneme", Date(now - (12 - i) * 1000L))
            val loaded = CrashSummaries.load(folder, Date(now))
            assertEquals(CrashSummaries.KEEP_FILES, loaded.size)
            assertFalse(loaded.any { it.text == "özet 0" })
            val text = LogShare.combined("CouchSubs Android", listOf("ceviri.log" to "satır"), loaded, Date(now))
            assertTrue(text.contains("\n\n=== çökme özetleri ===\n\n--- "))
            assertTrue(text.contains("özet 11"))
            assertEquals("x\n", LogShare.combined("x", emptyList()))
        } finally {
            folder.deleteRecursively()
        }
    }

    @Test fun exitSummaryNamesReasonAndMemory() {
        val text = CrashSummaries.exitSummary("crash_native", date("2026-11-30 11:42:20").time, "signal 11 (SIGSEGV)", 100,
            512_000, 900_000)
        assertTrue(text.contains("Neden: crash_native"))
        assertTrue(text.contains("Açıklama: signal 11 (SIGSEGV)"))
        assertTrue(text.contains("(ön planda)"))
        assertTrue(text.contains("pss 500 MB, rss 878 MB"))
    }
}
