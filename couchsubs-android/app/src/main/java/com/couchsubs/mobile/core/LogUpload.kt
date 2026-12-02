// SPDX-License-Identifier: AGPL-3.0-only
package com.couchsubs.mobile.core

import org.json.JSONException
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.GZIPOutputStream

/**
 * "Günlüğü gönder" (Profil › Hakkında, Günlükleri paylaş'ın yanında): maskelenmiş günlük metni ([LogShare.combined])
 * gzip'lenip CouchSubs günlük sunucusuna (server/logs) gönderilir; sunucu kısa bir kod döner (CS-7F3K9Q). Günlük 30 gün
 * sonra silinir. Kimlik, IP ya da hesap bilgisi gönderilmez; yalnız platform ve sürüm başlıkta gider. iPhone/Mac
 * core LogUpload.swift ve Windows LogUpload.cs ile aynı kurallar; yanıtlar ortak deneme dosyası log-upload.json ile sınanır.
 */
object LogUpload {
    /** Sunucu adresi (havuzun yanında, aynı Cloudflare hesabı). */
    const val DEFAULT_ENDPOINT = "https://couchsubs-logs.enmera.workers.dev/v1/logs"

    /** Sunucunun kabul ettiği en büyük sıkıştırılmış gövde. */
    const val MAX_BYTES = 5 * 1024 * 1024

    private val codePattern = Regex("^CS-[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$")

    sealed interface Outcome {
        data class Sent(val code: String) : Outcome
        /** IP başına saatlik sınır (429). */
        data object RateLimited : Outcome
        /** Sıkıştırılmış günlük 5 MB'tan büyük (413 ya da gönderilmeden). */
        data object TooLarge : Outcome
        /** Ağ hatası, sunucu hatası ya da anlaşılmayan yanıt. */
        data object Failed : Outcome
    }

    /** Gönderilecek isteğin başlıkları ve gövdesi (ağsız denenir). */
    data class Request(val url: String, val method: String, val headers: Map<String, String>, val body: ByteArray)

    /** Taşıyıcı: isteği gönderip (durum kodu, gövde) döner; ağ hatasında IOException. */
    fun interface Transport {
        @Throws(IOException::class)
        fun send(request: Request): Pair<Int, String>
    }

    /** RFC 1952 gzip. */
    fun compress(text: String): ByteArray =
        ByteArrayOutputStream().also { out -> GZIPOutputStream(out).use { it.write(text.toByteArray(Charsets.UTF_8)) } }.toByteArray()

    /** POST, `application/gzip`, platform ("android") ve sürüm başlıkta. */
    fun request(body: ByteArray, platform: String, version: String, url: String = DEFAULT_ENDPOINT) = Request(
        url = url,
        method = "POST",
        headers = mapOf("Content-Type" to "application/gzip", "X-CouchSubs-Platform" to platform, "X-CouchSubs-Version" to version),
        body = body,
    )

    /** 201 ve geçerli kod → gönderildi; 429 → sınır; 413 → büyük; gerisi hata. */
    fun outcome(status: Int, body: String): Outcome = when (status) {
        in 200..299 -> try {
            val code = JSONObject(body).opt("code")
            if (code is String && codePattern.matches(code)) Outcome.Sent(code) else Outcome.Failed
        } catch (error: JSONException) {
            Outcome.Failed
        }
        429 -> Outcome.RateLimited
        413 -> Outcome.TooLarge
        else -> Outcome.Failed
    }

    /** Metni (zaten maskelenmiş) sıkıştırıp gönderir. Ana iş parçacığında çağrılmaz. */
    fun send(text: String, platform: String, version: String, transport: Transport = HttpTransport): Outcome {
        val body = compress(text)
        if (body.size > MAX_BYTES) return Outcome.TooLarge
        return try {
            val (status, reply) = transport.send(request(body, platform, version))
            outcome(status, reply)
        } catch (error: IOException) {
            Outcome.Failed
        }
    }

    /** HttpURLConnection ile gerçek gönderim. */
    object HttpTransport : Transport {
        override fun send(request: Request): Pair<Int, String> {
            val connection = URL(request.url).openConnection() as HttpURLConnection
            try {
                connection.requestMethod = request.method
                connection.connectTimeout = 20_000
                connection.readTimeout = 60_000
                connection.doOutput = true
                connection.setFixedLengthStreamingMode(request.body.size)
                for ((name, value) in request.headers) connection.setRequestProperty(name, value)
                connection.outputStream.use { it.write(request.body) }
                val status = connection.responseCode
                val stream = if (status in 200..299) connection.inputStream else connection.errorStream
                val reply = try { stream?.use { it.readBytes().toString(Charsets.UTF_8) } ?: "" } catch (error: IOException) { "" }
                return status to reply
            } finally {
                connection.disconnect()
            }
        }
    }
}
