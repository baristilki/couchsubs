// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import java.util.Collections
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Yalnız ünlemden oluşan satır motora gitmez, aslı gösterilir (#1576; Mac/iPhone InterjectionTests.swift, Windows
 * InterjectionTests.cs aynı ortak deneme dosyasını, fixtures/interjections.json, okur).
 */
class InterjectionTest {
    private class Sender : SubtitleSender {
        val sent: MutableList<String> = Collections.synchronizedList(mutableListOf())
        override fun sendSubtitle(text: String, durationMs: Int, box: TextBox?, replaces: Boolean) { sent.add(text) }
        override fun clear() {}
    }

    private class Result(val requested: List<String>, val sent: List<String>, val log: List<String>, val origins: List<String>)

    @Test fun sharedInterjectionCases() {
        val root = JSONObject(Fixtures.text("interjections.json"))
        val only = root.getJSONArray("only")
        assertTrue(only.length() > 20)
        for (i in 0 until only.length()) assertTrue(only.getString(i), Interjection.isOnly(only.getString(i)))
        val not = root.getJSONArray("not")
        for (i in 0 until not.length()) assertFalse(not.getString(i), Interjection.isOnly(not.getString(i)))
    }

    private fun run(line: String, showNames: Boolean = true, pack: Map<String, String> = emptyMap()): Result {
        val requested = Collections.synchronizedList(mutableListOf<String>())
        val log = Collections.synchronizedList(mutableListOf<String>())
        val origins = Collections.synchronizedList(mutableListOf<String>())
        val sender = Sender()
        val executor = Executors.newSingleThreadExecutor()
        var now = 0L
        val pipeline = SubtitlePipeline({ requested.add(it); "TR: $it" }, sender, { now }, executor)
        pipeline.showSpeakerNames = { showNames }
        pipeline.onLog = { log.add(it) }
        pipeline.onPairShown = { origins.add(it.origin) }
        if (pack.isNotEmpty()) pipeline.packLookup = { text -> pack[text]?.let { PackMatch(it) } }
        repeat(3) {
            pipeline.process(Reading.fromText(line), CropRegion().box)
            now += 100
        }
        executor.shutdown()
        assertTrue(executor.awaitTermination(30, TimeUnit.SECONDS))
        return Result(requested.toList(), sender.sent.toList(), log.toList(), origins.toList())
    }

    @Test fun interjectionIsShownAsIsWithoutTheEngine() {
        val result = run("Hey!")
        assertEquals(emptyList<String>(), result.requested)
        assertEquals(listOf("Hey!"), result.sent)
        assertEquals(listOf(SubtitlePipeline.ORIGINAL), result.origins)
        assertTrue(result.log.toString(), result.log.any { it.contains("ünlem, aslı gösterildi") })
    }

    @Test fun speakerNameIsKeptOnInterjection() {
        val named = run("Lucia: Hey!")
        assertEquals(emptyList<String>(), named.requested)
        assertEquals(listOf("Lucia: Hey!"), named.sent)
        assertEquals(listOf("Hey!"), run("Lucia: Hey!", showNames = false).sent)
    }

    @Test fun packTranslationDoesNotOverrideInterjection() {
        val result = run("Oh, hey.", pack = mapOf("Oh, hey." to "Ah, selam."))
        assertEquals(emptyList<String>(), result.requested)
        assertEquals(listOf("Oh, hey."), result.sent)
    }

    @Test fun interjectionWithWordsIsTranslated() {
        val result = run("Hey, wait up!")
        assertEquals(listOf("Hey, wait up!"), result.requested)
        assertEquals(listOf("TR: Hey, wait up!"), result.sent)
    }
}
