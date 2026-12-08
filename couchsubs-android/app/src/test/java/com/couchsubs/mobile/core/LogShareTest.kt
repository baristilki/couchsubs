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

    @Test fun dropsDecoderAndSystemDebugLines() {
        // CS-EE2VKK biçiminde (Xiaomi, beta.121): kod çözücünün D satırları arabelleği 13 sn'de dolduruyordu.
        val logcat = listOf(
            "12-02 12:52:03.667 26923 28647 D Codec2BufferUtils: usePlaneSize=0 planeSize=3133440 bufferSize=3110400",
            "12-02 12:52:03.707 26923 28647 D Codec2Buffer: ConstGraphicBlockBuffer::canCopy: wrapped ; buffer ref doesn't exist",
            "12-02 12:52:03.710 26923 26923 D VRI[MainActivity]: onFocusEvent true",
            "12-02 12:52:03.711 26923 26923 I MIUIInput: [MotionEvent] ViewRootImpl windowName",
            "12-02 12:52:03.712 26923 28650 I CouchSubsChiaki: Session has quit",
            "12-02 12:52:03.713 26923 28651 I CouchSubsSession: PS5 oturumu: kopma nedeni NETWORK",
            "12-02 12:52:03.714 26923 28647 W Codec2Buffer: arabellek kopyalanamadı",
            "12-02 12:52:03.715 26923 28647 E MediaCodec: Codec reported err 0x80000000",
        ).joinToString("\n")
        assertEquals(listOf(
            "12-02 12:52:03.711 26923 26923 I MIUIInput: [MotionEvent] ViewRootImpl windowName",
            "12-02 12:52:03.712 26923 28650 I CouchSubsChiaki: Session has quit",
            "12-02 12:52:03.713 26923 28651 I CouchSubsSession: PS5 oturumu: kopma nedeni NETWORK",
            "12-02 12:52:03.714 26923 28647 W Codec2Buffer: arabellek kopyalanamadı",
            "12-02 12:52:03.715 26923 28647 E MediaCodec: Codec reported err 0x80000000",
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
