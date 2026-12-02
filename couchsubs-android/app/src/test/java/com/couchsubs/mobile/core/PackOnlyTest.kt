// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import java.util.Collections
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/**
 * "Yalnızca Oyun Paketi" (#1431): anahtar açıkken pakette eşleşmeyen okuma canlı çeviriye gitmez, kapalıyken gider;
 * paketler kullanılmıyorsa anahtar etkisizdir. Ortak deneme dosyası fixtures/pack-only.json (core/Tests/CouchSubsCoreTests/
 * Fixtures kopyası; Mac PackOnlyTests.swift ve Windows PackOnlyTests.cs aynı dosyayı okur).
 */
class PackOnlyTest {
    private val fixture get() = JSONObject(Fixtures.text("pack-only.json"))

    private fun active(item: JSONObject) = PackOnlyMode.active(item.getBoolean("gamePacks"), item.getString("source"),
        item.getString("target"), item.getBoolean("packOnly"))

    @Test fun modes() {
        val modes = fixture.getJSONArray("modes")
        for (i in 0 until modes.length()) {
            val item = modes.getJSONObject(i)
            assertEquals(item.toString(), item.getBoolean("active"), active(item))
        }
    }

    @Test fun pipeline() {
        val cases = fixture.getJSONArray("pipeline")
        for (i in 0 until cases.length()) {
            val item = cases.getJSONObject(i)
            val name = item.getString("name")
            val settings = item.getJSONObject("settings")
            val packs = settings.getBoolean("gamePacks") && settings.getString("source") == "en" && settings.getString("target") == "tr"
            val packJson = item.getJSONObject("pack")
            val pack = packJson.keys().asSequence().associateWith { packJson.getString(it) }
            val reads = mutableListOf<String>()
            val parts = item.getJSONArray("reads")
            for (j in 0 until parts.length()) {
                val read = parts.getJSONObject(j)
                repeat(read.getInt("times")) { reads.add(read.getString("text")) }
            }
            val frameMs = item.getLong("frameMs")
            val executor = Executors.newSingleThreadExecutor()
            val requested = Collections.synchronizedList(mutableListOf<String>())
            val sent = Collections.synchronizedList(mutableListOf<String>())
            val log = Collections.synchronizedList(mutableListOf<String>())
            var clears = 0
            val translator = object : TextTranslator {
                override fun translate(text: String): String {
                    requested.add(text)
                    return "TR: " + GrowingLinesTest.rot13(text)
                }
            }
            val sender = object : SubtitleSender {
                override fun sendSubtitle(text: String, durationMs: Int, box: TextBox?, replaces: Boolean) { sent.add(text) }
                override fun clear() { clears++ }
            }
            var time = 0L
            val packOnly = active(settings)
            val pipeline = SubtitlePipeline(translator, sender, { time }, executor).apply {
                this.packOnly = { packOnly }
                if (packs) packLookup = { text -> pack[text]?.let { PackMatch(it) } }
                onLog = { log.add(it) }
            }
            try {
                for (text in reads) {
                    pipeline.process(Reading.fromText(text), CropRegion().box)
                    executor.submit {}.get(5, TimeUnit.SECONDS)
                    time += frameMs
                }
                executor.submit {}.get(5, TimeUnit.SECONDS)
            } finally {
                executor.shutdownNow()
            }
            val shown = sent.map { if (it.startsWith("TR: ")) GrowingLinesTest.rot13(it.removePrefix("TR: ")) else it }
            val trace = "$name\nmotor: $requested\ngösterilen: $shown\ntemizleme: $clears\n" + log.joinToString("\n")
            val expect = item.getJSONObject("expect")
            val calls = expect.getJSONArray("engineCalls")
            assertEquals(trace, (0 until calls.length()).map { calls.getString(it) }, requested.toList())
            val expectedShown = expect.getJSONArray("shown")
            assertEquals(trace, (0 until expectedShown.length()).map { expectedShown.getString(it) }, shown)
            assertTrue(trace, clears >= expect.getInt("minClears"))
            assertEquals(trace, expect.getBoolean("skippedLog"), log.any { it.contains("pakette yok, atlandı") })
        }
    }
}
