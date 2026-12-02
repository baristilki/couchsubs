// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import java.util.Collections
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * Yazı tanımanın altyazıda yaptığı iki okuma hatası (GTA 6): Latin satırda tek tük Kiril/Yunan harf ve iki kez okunan
 * konuşan adı. Kurallar ortak deneme dosyasından (fixtures/ocr-misreads.json, core/Tests/CouchSubsCoreTests/Fixtures
 * kopyası; Mac OcrMisreadTests.swift ve Windows OcrMisreadTests.cs aynı dosyayı okur).
 */
class OcrMisreadTest {
    private val root = JSONObject(Fixtures.text("ocr-misreads.json"))

    private fun objects(name: String) = root.getJSONArray(name).let { array -> (0 until array.length()).map { array.getJSONObject(it) } }

    @Test fun strayLookalikeLettersBecomeLatin() {
        for (vector in objects("latin")) {
            assertEquals(vector.getString("in"), vector.getString("out"), LatinLookalikes.fold(vector.getString("in")))
        }
    }

    @Test fun repeatedSpeakerNameIsCollapsed() {
        for (vector in objects("repeatedName")) {
            assertEquals(vector.getString("in"), vector.getString("out"), SpeakerPrefix.collapsingRepeatedName(vector.getString("in")))
        }
    }

    /** Altyazı hattı okumayı çevirmeden önce düzeltir: çevirmene adsız, Latin harfli cümle gider. */
    @Test fun pipelineTranslatesTheCorrectedLine() {
        for (vector in objects("pipeline")) {
            val read = vector.getString("read")
            assertEquals(read, listOf(vector.getString("requested")), translate(List(6) { read }))
        }
    }

    private fun translate(frames: List<String>): List<String> {
        val executor = Executors.newSingleThreadExecutor()
        val requested = Collections.synchronizedList(mutableListOf<String>())
        val translator = object : TextTranslator {
            override fun translate(text: String): String {
                requested.add(text)
                return "TR: $text"
            }
        }
        val sender = object : SubtitleSender {
            override fun sendSubtitle(text: String, durationMs: Int, box: TextBox?, replaces: Boolean) {}
            override fun clear() {}
        }
        var time = 0L
        val pipeline = SubtitlePipeline(translator, sender, { time }, executor)
        try {
            for (frame in frames) {
                pipeline.process(Reading(listOf(TextLine(frame, TextBox(0.30, 0.85, 0.70, 0.90)))), TextBox(0.0, 0.0, 1.0, 1.0))
                executor.submit {}.get(5, TimeUnit.SECONDS)
                time += 150
            }
            return requested.toList()
        } finally {
            executor.shutdownNow()
        }
    }
}
