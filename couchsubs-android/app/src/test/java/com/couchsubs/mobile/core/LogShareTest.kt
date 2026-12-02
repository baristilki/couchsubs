// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * "Günlükleri paylaş": paylaşılan dosyada kişisel veri kalmaz. Kurallar ortak deneme dosyasından (fixtures/log-redaction.json,
 * core/Tests/CouchSubsCoreTests/Fixtures kopyası; iPhone/Mac LogShareTests.swift aynı dosyayı okur).
 */
class LogShareTest {
    @Test fun sharedRedactionCases() {
        val cases = JSONArray(Fixtures.text("log-redaction.json"))
        assertTrue(cases.length() > 10)
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            assertEquals(case.getString("input"), case.getString("expected"), LogShare.redact(case.getString("input")))
        }
    }

    @Test fun combinesLogsAndMarksMissing() {
        val text = LogShare.combined("CouchSubs Android 1.0", listOf(
            "logcat" to "PS5 kaydı başlıyor: 192.168.1.20, hesap kimliği q83vEjRWeJA=",
            "tvinstall.log" to null,
        ))
        assertTrue(text.startsWith("CouchSubs Android 1.0\n\n===== logcat =====\n\nPS5 kaydı başlıyor: 192.168.1.20, hesap kimliği ***\n"))
        assertFalse(text.contains("q83vEjRWeJA"))
        assertTrue(text.endsWith("===== tvinstall.log =====\n\n(yok)\n"))
    }

    @Test fun dropsLibraryNoiseKeepsAppLinesAndWarnings() {
        // CS-QF3P3E biçiminde (sentetik satırlar): ML Kit, TensorFlow Lite ve çevirmen dökümü atılır.
        val logcat = listOf(
            "11-30 13:32:33.097 10222 17265 D PipelineManager: Start process NV21",
            "11-30 13:32:33.102 10222 17677 I tflite  : Replacing 44 out of 46 node(s) with delegate",
            "11-30 13:33:13.635 10222 17452 I native  : Query (raw): Later yeah?",
            "11-30 13:32:34.185 10222 17396 D BufferPoolAccessor2.0: bufferpool2 9 total buffers",
            "11-30 13:33:09.486 10222 17674 I CouchSubsService: düşen satır [PhoneTrace] telefon açıldı: \"\"",
            "11-30 13:33:13.700 10222 17452 E native  : model yüklenemedi",
            "11-30 13:33:14.000 10222 17452 W tflite  : delegate kullanılamadı",
            "devam satırı",
        ).joinToString("\n")
        assertEquals(listOf(
            "11-30 13:33:09.486 10222 17674 I CouchSubsService: düşen satır [PhoneTrace] telefon açıldı: \"\"",
            "11-30 13:33:13.700 10222 17452 E native  : model yüklenemedi",
            "11-30 13:33:14.000 10222 17452 W tflite  : delegate kullanılamadı",
            "devam satırı",
        ).joinToString("\n"), LogShare.withoutLibraryNoise(logcat))
    }

    @Test fun tailKeepsWholeLines() {
        val file = File.createTempFile("log-share", ".log")
        try {
            assertNull(LogShare.tail(File(file.path + ".yok")))
            file.writeText("a".repeat(LogShare.MAX_BYTES_PER_LOG) + "\nson satır\n")
            assertEquals("son satır\n", LogShare.tail(file))
        } finally {
            file.delete()
        }
    }
}

/** "Bağlanıyor…" 30 sn'yi geçince nedeni söylenir (core LogShareTests.swift ve Windows ConnectingHintTests ile aynı). */
class ConnectingHintTest {
    @Test fun reasonAfterThirtySeconds() {
        assertNull(ConnectingHint.reason(29_000, ConnectStep.WAKING))
        assertEquals(ConnectStep.WAKING, ConnectingHint.reason(30_000, ConnectStep.WAKING))
        assertEquals(ConnectStep.OPENING, ConnectingHint.reason(45_000, ConnectStep.OPENING))
        assertEquals(ConnectStep.NO_ANSWER, ConnectingHint.reason(60_000, null))
    }
}
