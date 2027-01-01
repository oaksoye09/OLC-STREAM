package com.olcayaksoy01.olcstream.core

import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import okhttp3.ConnectionSpec
import okhttp3.OkHttpClient
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

interface Fetcher {
    /** Yanıtı akış olarak verir: listeler onlarca megabayt olabilir, belleğe metin olarak alınmaz. */
    suspend fun <T> fetch(url: String, read: (InputStream) -> T): T

    /** Başlık isteyen servisler için. `body` verilirse JSON olarak gönderilir. */
    suspend fun <T> send(url: String, headers: Map<String, String>, body: String? = null, method: String? = null, read: (InputStream) -> T): T = fetch(url, read)
}

object Http : Fetcher {
    const val USER_AGENT = "OlcStream"
    /** Kullanıcı başka bir ad yazdıysa o, yoksa uygulamanın adı. */
    @Volatile var agent = USER_AGENT

    // Sunucuların çoğu yalnızca http sunar. Adresler parola içerdiği için yanıtlar önbelleklenmez.
    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .dns(ChosenDns)
        .connectionSpecs(listOf(ConnectionSpec.COMPATIBLE_TLS, ConnectionSpec.CLEARTEXT))
        .build()

    override suspend fun <T> fetch(url: String, read: (InputStream) -> T): T = send(url, emptyMap(), read = read)

    override suspend fun <T> send(url: String, headers: Map<String, String>, body: String?, method: String?, read: (InputStream) -> T): T = runInterruptible(Dispatchers.IO) {
        val request = try {
            Request.Builder().url(url).header("User-Agent", agent).apply {
                for ((name, value) in headers) header(name, value)
                if (body != null || method != null) method(method ?: "POST", body?.toRequestBody("application/json".toMediaType()) ?: if (method == "GET" || method == "HEAD") null else ByteArray(0).toRequestBody())
            }.build()
        } catch (_: IllegalArgumentException) {
            throw SourceException("Adres geçersiz.")
        }
        try {
            client.newCall(request).execute().use { response ->
                if (response.code == 401 || response.code == 403) throw SourceException("Sunucu girişi kabul etmedi (${response.code}). Kullanıcı adı ve parolayı kontrol et.")
                if (!response.isSuccessful) throw SourceException("Sunucu hata verdi (${response.code}).")
                read(response.body.byteStream())
            }
        } catch (_: SSLException) {
            throw SourceException("Güvenli bağlantı kurulamadı. Adresin başına http:// yazarak dene.")
        } catch (error: java.io.InterruptedIOException) {
            if (Thread.interrupted()) throw InterruptedException()
            throw SourceException("Sunucu zamanında yanıt vermedi.")
        } catch (_: IOException) {
            throw SourceException("Sunucuya ulaşılamadı. Adresi ve internet bağlantını kontrol et.")
        }
    }
}
