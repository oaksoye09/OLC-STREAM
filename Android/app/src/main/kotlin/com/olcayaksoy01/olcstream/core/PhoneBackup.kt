package com.olcayaksoy01.olcstream.core

import java.security.GeneralSecurityException
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/**
 * iPhone'daki Olc Stream'in yedek dosyası. Yalnızca hesaplar alınır.
 * Dosya düzeni: 5 bayt imza, 16 bayt tuz, 12 bayt sayaç, ardından AES-256-GCM ile şifrelenmiş JSON ve etiketi.
 */
object PhoneBackup {
    private val signature = "OLCY1".toByteArray()
    private const val SALT = 16
    private const val NONCE = 12

    class Result(val accounts: List<Account>, /** Android'de henüz açılmayan hesap türleri (Plex, Stalker…). */ val skipped: Int)

    fun open(data: ByteArray, password: String): Result {
        val header = signature.size + SALT + NONCE
        if (data.size <= header || !data.copyOf(signature.size).contentEquals(signature)) throw SourceException("Bu dosya bir Olc Stream yedeği değil.")
        val salt = data.copyOfRange(signature.size, signature.size + SALT)
        val plain = try {
            Cipher.getInstance("AES/GCM/NoPadding").run {
                init(Cipher.DECRYPT_MODE, SecretKeySpec(key(password, salt), "AES"), GCMParameterSpec(128, data, signature.size + SALT, NONCE))
                updateAAD(signature)
                doFinal(data, header, data.size - header)
            }
        } catch (_: GeneralSecurityException) {
            throw SourceException("Yedek parolası yanlış.")
        }
        return try { read(lenientJson.parseToJsonElement(plain.toString(Charsets.UTF_8))) } catch (_: SerializationException) { throw SourceException("Yedek okunamadı.") }
    }

    /** PBKDF2-HMAC-SHA256, tek blok (32 bayt). Android 7'de hazır sınıfı yoktur. */
    private fun key(password: String, salt: ByteArray): ByteArray {
        val mac = Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(password.toByteArray().ifEmpty { ByteArray(1) }, "HmacSHA256")) }
        var block = mac.doFinal(salt + byteArrayOf(0, 0, 0, 1))
        val result = block.copyOf()
        repeat(600_000 - 1) {
            block = mac.doFinal(block)
            for (index in result.indices) result[index] = (result[index].toInt() xor block[index].toInt()).toByte()
        }
        return result
    }

    private fun ByteArray.ifEmpty(other: () -> ByteArray) = if (isEmpty()) other() else this

    private fun read(root: JsonElement): Result {
        val entries = (root as? JsonObject)?.get("entries") as? JsonArray ?: return Result(emptyList(), 0)
        val accounts = entries.mapNotNull { entry ->
            val source = (entry as? JsonObject)?.get("source") as? JsonObject ?: return@mapNotNull null
            val secret = entry["secret"] as? JsonObject ?: return@mapNotNull null
            val (id, name) = (source.text("id") ?: return@mapNotNull null) to (source.text("name") ?: "Hesap")
            val xtream = (secret["xtream"] as? JsonObject)?.get("_0") as? JsonObject
            val playlist = ((secret["playlist"] as? JsonObject)?.get("_0") as? JsonPrimitive)?.contentOrNull
            when {
                xtream != null -> Account(id, name, xtream.text("server") ?: return@mapNotNull null, xtream.text("username").orEmpty(), xtream.text("password").orEmpty())
                playlist != null -> Account(id, name, playlist = playlist)
                else -> null
            }
        }
        return Result(accounts, entries.size - accounts.size)
    }
}
