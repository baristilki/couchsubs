// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONArray
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException
import java.util.zip.GZIPInputStream

/**
 * "Günlüğü gönder": gzip gövde, istek ve sunucu yanıtları (fixtures/log-upload.json, core/Tests/CouchSubsCoreTests/Fixtures
 * kopyası; iPhone/Mac LogUploadTests.swift ve Windows LogUploadTests.cs aynı dosyayı okur). Ağ yok: sahte taşıyıcı.
 */
class LogUploadTest {
    private fun label(outcome: LogUpload.Outcome) = when (outcome) {
        is LogUpload.Outcome.Sent -> "sent:${outcome.code}"
        LogUpload.Outcome.RateLimited -> "rate_limited"
        LogUpload.Outcome.TooLarge -> "too_large"
        LogUpload.Outcome.Failed -> "failed"
    }

    @Test fun sharedResponseCases() {
        val cases = JSONArray(Fixtures.text("log-upload.json"))
        assertTrue(cases.length() > 8)
        for (i in 0 until cases.length()) {
            val case = cases.getJSONObject(i)
            val status = case.getInt("status")
            val body = case.getString("body")
            assertEquals("$status $body", case.getString("expected"), label(LogUpload.outcome(status, body)))
        }
    }

    @Test fun compressesToGzipThatOpensBack() {
        val text = "[10:00] PS5 bağlandı 192.168.1.20\n" + "altyazı satırı\n".repeat(2000)
        val body = LogUpload.compress(text)
        assertArrayEquals(byteArrayOf(0x1f, 0x8b.toByte(), 8), body.copyOfRange(0, 3))
        assertTrue(body.size < text.toByteArray().size / 5)
        assertEquals(text, GZIPInputStream(body.inputStream()).readBytes().toString(Charsets.UTF_8))
    }

    @Test fun requestIsGzipPostWithPlatform() {
        val body = LogUpload.compress("günlük")
        val request = LogUpload.request(body, "android", "0.1.0-beta.112")
        assertEquals(LogUpload.DEFAULT_ENDPOINT, request.url)
        assertEquals("POST", request.method)
        assertEquals("application/gzip", request.headers["Content-Type"])
        assertEquals("android", request.headers["X-CouchSubs-Platform"])
        assertEquals("0.1.0-beta.112", request.headers["X-CouchSubs-Version"])
        assertFalse(request.headers.keys.any { it.equals("Authorization", ignoreCase = true) })
    }

    @Test fun sendUsesTransportAndMapsResult() {
        var sent: ByteArray? = null
        val ok = LogUpload.send("günlük", "android", "1.0") { request ->
            sent = request.body
            201 to """{"code":"CS-7F3K9Q"}"""
        }
        assertEquals(LogUpload.Outcome.Sent("CS-7F3K9Q"), ok)
        assertArrayEquals(byteArrayOf(0x1f, 0x8b.toByte()), sent!!.copyOfRange(0, 2))
        assertEquals(LogUpload.Outcome.Failed, LogUpload.send("günlük", "android", "1.0") { throw IOException("ağ yok") })
    }

    @Test fun combinedTextIsMaskedBeforeSending() {
        val text = LogShare.combined("CouchSubs Android 1.0", listOf(
            "logcat" to "Authorization: DeepL-Auth-Key abc:fx\nGemini AIzaSyA1b2C3d4E5f6G7h8 hata 400",
        ))
        assertTrue(text.contains("Authorization: ***\nGemini *** hata 400"))
        assertFalse(text.contains("AIza"))
    }
}
