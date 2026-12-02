// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Menü sırasında gelen altyazı (Windows MenuPausedSenderTests ve Mac/iPhone MenuHeldSenderTests ile aynı). */
class MenuHeldSenderTest {
    private class Sink : SubtitleSender {
        val sent = mutableListOf<String>()
        var clears = 0
        override fun sendSubtitle(text: String, durationMs: Int, box: TextBox?, replaces: Boolean) { sent += text }
        override fun clear() { clears++ }
    }

    @Test
    fun menuLabelsAreNotSentAfterARealMenu() {
        val sink = Sink()
        var menu = false
        var time = 0L
        val log = mutableListOf<String>()
        val sender = MenuHeldSender(sink, { menu }, { log += it }, { time })
        sender.sendSubtitle("Bir")
        menu = true
        time = 100
        sender.sendSubtitle("RESTORE DEFAULT")
        sender.clear()
        menu = false
        time = 3000
        sender.sendSubtitle("İki")
        assertEquals(listOf("Bir", "İki"), sink.sent)
        assertEquals(1, sink.clears)
        assertTrue(log.any { it.contains("menü sırasında bekletildi") && it.contains("RESTORE DEFAULT") })
    }

    /**
     * #1240: karanlık balık tutma sahnesinde tuş ipucu ve görev yazısı birlikte belirince menü sanılıyordu; o sırada gelen
     * konuşma satırı TV'ye hiç gitmiyordu. Satır bekletilir, menü kapanınca (yeni satır gelmese de) gönderilir.
     */
    @Test
    fun dialogueDuringAFalseMenuReachesTheTv() {
        val sink = Sink()
        var menu = true
        var time = 0L
        val log = mutableListOf<String>()
        val sender = MenuHeldSender(sink, { menu }, { log += it }, { time })
        assertTrue(sender.poll())
        time = 400
        sender.sendSubtitle("Lucia: Balık yine kaçtı.")
        time = 900
        sender.sendSubtitle("Jason: Sabret biraz, gelecek.")
        assertTrue(sink.sent.isEmpty())
        menu = false
        time = 1500
        assertFalse(sender.poll())
        assertEquals(listOf("Lucia: Balık yine kaçtı.", "Jason: Sabret biraz, gelecek."), sink.sent)
        assertTrue(log.any { it.contains("menü kapanınca gönderildi") && it.contains("Jason") })
    }

    /**
     * #1240 (Windows beta.118, Xbox, GTA 6 ara sahnesi, günlük 2026-12-01 19:37:02-19:37:05): ekran yazıları menü sanıldı
     * (3187 ms); "Evet, tamam." ve "Hey, evet, ver onu." bekletildi, menü kapanınca yalnız sonuncusu gitti. Bekletilen
     * bütün konuşma satırları sırayla gönderilir.
     */
    @Test
    fun everyHeldDialogueLineIsSentInOrderAfterAFalseMenu() {
        val sink = Sink()
        var menu = true
        var time = 0L
        val log = mutableListOf<String>()
        val sender = MenuHeldSender(sink, { menu }, { log += it }, { time })
        assertTrue(sender.poll())
        time = 825
        sender.sendSubtitle("Evet, tamam.")
        time = 2051
        sender.sendSubtitle("Hey, evet, ver onu.")
        menu = false
        time = 3187
        assertFalse(sender.poll())
        assertEquals(listOf("Evet, tamam.", "Hey, evet, ver onu."), sink.sent)
        assertFalse(log.any { it.contains("gönderilmedi") })
    }

    /** #1240 günlüğü (19:44-19:45): kısa satırlar ("N'aber, Jay?", "Tabii.") konuşma süzgecinden düşmez. */
    @Test
    fun shortDialogueLinesAreNotDroppedAfterAFalseMenu() {
        val sink = Sink()
        var menu = true
        var time = 0L
        val sender = MenuHeldSender(sink, { menu }, clock = { time })
        sender.poll()
        time = 1704
        sender.sendSubtitle("N'aber, Jay?")
        menu = false
        time = 2859
        sender.poll()
        menu = true
        time = 10_000
        sender.poll()
        time = 10_566
        sender.sendSubtitle("Tabii.")
        time = 11_488
        sender.sendSubtitle("Tabii komisyonumu isterim ama ne olursa olsun,")
        sender.sendSubtitle("RESTORE DEFAULT")
        sender.sendSubtitle("Resume Game")
        menu = false
        time = 11_766
        sender.poll()
        assertEquals(listOf("N'aber, Jay?", "Tabii.", "Tabii komisyonumu isterim ama ne olursa olsun,"), sink.sent)
    }

    @Test
    fun spokenLine() {
        for ((text, spoken) in listOf("Evet, tamam." to true, "N'aber, Jay?" to true, "Tabii." to true, "Of, siktir-" to true,
                "Yukarıda, anlıyor musun," to true, "Lucia: bak" to true, "RESTORE DEFAULT" to false,
                "Resume Game" to false, "1.00km" to false, "$500." to false)) {
            assertEquals(text, spoken, SilenceWatch.isSpokenLine(text))
        }
    }

    @Test
    fun oldHeldLineIsNotSentAfterALongMenu() {
        val sink = Sink()
        var menu = true
        var time = 0L
        val sender = MenuHeldSender(sink, { menu }, clock = { time })
        sender.sendSubtitle("Lucia: Balık yine kaçtı.")
        menu = false
        time = 10_000
        sender.poll()
        assertTrue(sink.sent.isEmpty())
    }

    @Test
    fun shortMenuSendsEveryHeldLineAtOnce() {
        val sink = Sink()
        var menu = true
        var time = 0L
        val sender = MenuHeldSender(sink, { menu }, clock = { time })
        sender.sendSubtitle("Bir")
        time = 100
        sender.sendSubtitle("İki")
        menu = false
        time = 200
        sender.poll()
        assertEquals(listOf("Bir", "İki"), sink.sent)
    }
}
