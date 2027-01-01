package com.olcayaksoy01.olcstream.core

import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import okhttp3.ConnectionSpec
import okhttp3.OkHttpClient
import okhttp3.Request

interface Fetcher {
    /** Yanıtı akış olarak verir: listeler onlarca megabayt olabilir, belleğe metin olarak alınmaz. */
    suspend fun <T> fetch(url: String, read: (InputStream) -> T): T
}

object Http : Fetcher {
    const val USER_AGENT = "OlcStream"

    // Sunucuların çoğu yalnızca http sunar. Adresler parola içerdiği için yanıtlar önbelleklenmez.
    val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .connectionSpecs(listOf(ConnectionSpec.COMPATIBLE_TLS, ConnectionSpec.CLEARTEXT))
        .build()

    override suspend fun <T> fetch(url: String, read: (InputStream) -> T): T = runInterruptible(Dispatchers.IO) {
        val request = try {
            Request.Builder().url(url).header("User-Agent", USER_AGENT).build()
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
