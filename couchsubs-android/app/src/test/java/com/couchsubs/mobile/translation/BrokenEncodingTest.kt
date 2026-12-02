// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.translation

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Yapay zekânın bozuk kodlamalı yanıtı (#1551; Mac/iPhone AITranslationTests, Windows AiTranslatorTests ile aynı durumlar). */
class BrokenEncodingTest {
    /** Sırayla verilen Claude yanıtlarını döner (bitince sonuncusu); istek gövdelerini saklar. */
    private class ScriptedClaude(vararg replies: String) : Http {
        private val replies = replies.toMutableList()
        val bodies = mutableListOf<String>()
        override fun send(method: String, url: String, headers: Map<String, String>, body: String?, timeoutMs: Int): Pair<Int, String> {
            bodies.add(body ?: "")
            val text = if (replies.size > 1) replies.removeAt(0) else replies.first()
            val reply = JSONObject().put("content", JSONArray().put(JSONObject().put("type", "text").put("text", text)))
            return 200 to reply.toString()
        }
    }

    private val model = AiModel("claude-haiku-5-5", "Hızlı")

    private fun user(body: String): String =
        JSONObject(body).getJSONArray("messages").let { it.getJSONObject(it.length() - 1).getString("content") }

    /** "Saƒü ol" baytları geri çevrilip "Sağ ol" olur; yeniden istek gitmez; gerçek Türkçe yanıta dokunulmaz. */
    @Test fun brokenEncodingReplyIsRepaired() {
        val http = ScriptedClaude("[\"Saƒü ol. G√∂rd√ºn m√º?\"]")
        val translator = AiTranslator(AiProvider.CLAUDE, "key", model, { "yerel: $it" }, http, budget = RequestBudget(1000))
        assertEquals("Sağ ol. Gördün mü?", translator.translate("Thanks, you see that?"))
        assertEquals("Sağ ol. Gördün mü?", translator.translate("Thanks, you see that?"))
        assertEquals(1, http.bodies.size)

        val turkish = ScriptedClaude("[\"Ağaç, şöyle; İyi öğle! Çünkü Iğdır ıslak, hâlâ…\"]")
        val clean = AiTranslator(AiProvider.CLAUDE, "key", model, { "yerel: $it" }, turkish, budget = RequestBudget(1000))
        assertEquals("Ağaç, şöyle; İyi öğle! Çünkü Iğdır ıslak, hâlâ…", clean.translate("Tree."))
        assertEquals(1, turkish.bodies.size)
    }

    /** Onarılamayan yanıt bağlamsız bir kez yeniden istenir; o da bozuksa ücretsiz motor çevirir, önbelleğe yazılmaz. */
    @Test fun unrepairableEncodingIsAskedAgainThenFallsBack() {
        val http = ScriptedClaude("[\"Merhaba.\"]", "[\"Sa� ol.\"]", "[\"Sağ ol.\"]", "[\"Sa� ol.\"]")
        val translator = AiTranslator(AiProvider.CLAUDE, "key", model, { "yerel: $it" }, http, budget = RequestBudget(1000))
        translator.translate("Hello.")
        assertEquals("Sağ ol.", translator.translate("Thanks."))
        assertEquals(3, http.bodies.size)
        assertTrue(user(http.bodies[1]).contains("Previous subtitles"))
        assertFalse(user(http.bodies[2]).contains("Previous subtitles"))

        assertEquals("yerel: Bye.", translator.translate("Bye."))
        assertEquals(5, http.bodies.size)
        translator.translate("Bye.")
        assertEquals(7, http.bodies.size)
    }
}
