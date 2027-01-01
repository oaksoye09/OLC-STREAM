package com.olcayaksoy01.olcstream.core

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import java.util.zip.InflaterInputStream

/** Listelerin telefonda saklanan hâli. Yüz bin kayıt JSON'la saniyeler sürer, bu düzen çok daha hızlı okunur. */
object CatalogFile {
    private const val VERSION = 1

    /** İçerik diskteki ile aynıysa dosyaya dokunmaz ve `false` verir. */
    fun write(file: File, catalog: RawCatalog): Boolean {
        val temporary = File(file.path + ".yeni")
        temporary.outputStream().use { raw ->
            DataOutputStream(DeflaterOutputStream(raw, Deflater(Deflater.BEST_SPEED), 1 shl 16).buffered(1 shl 16)).use { out ->
                out.writeInt(VERSION)
                out.writeInt(catalog.categories.size)
                for (category in catalog.categories) { out.text(category.id); out.text(category.name) }
                out.writeInt(catalog.items.size)
                for (item in catalog.items) {
                    out.text(item.id.substringAfter('/')); out.writeByte(item.kind.ordinal); out.text(item.name); out.text(item.artwork)
                    out.text(item.category); out.writeInt(item.remoteId); out.text(item.extension); out.text(item.genre)
                    out.writeLong(item.addedAt); out.text(item.direct)
                }
            }
        }
        if (isSame(temporary, file)) { temporary.delete(); return false }
        if (!temporary.renameTo(file)) throw IOException("Liste kaydedilemedi")
        return true
    }

    private fun isSame(one: File, other: File): Boolean {
        if (!other.exists() || one.length() != other.length()) return false
        one.inputStream().buffered(1 shl 16).use { first -> other.inputStream().buffered(1 shl 16).use { second ->
            while (true) { val byte = first.read(); if (byte != second.read()) return false; if (byte < 0) return true }
        } }
        @Suppress("UNREACHABLE_CODE") return true
    }

    fun read(file: File, account: String): RawCatalog? {
        if (!file.exists()) return null
        return try {
            DataInputStream(InflaterInputStream(file.inputStream().buffered(1 shl 16)).buffered(1 shl 16)).use { input ->
                if (input.readInt() != VERSION) return null
                // Kategori, tür ve uzantı on binlerce kayıtta yinelenir, bellekte bir kez durur.
                val shared = HashMap<String, String>()
                fun once(text: String?) = text?.let { shared.getOrPut(it) { it } }
                val categories = List(input.readInt()) { Category(input.text()!!, input.text()!!) }
                val items = List(input.readInt()) {
                    MediaItem(
                        id = "$account/${input.text()}", account = account, kind = MediaKind.entries[input.readByte().toInt()], name = input.text()!!,
                        artwork = input.text(), category = once(input.text())!!, remoteId = input.readInt(), extension = once(input.text()),
                        genre = once(input.text()), addedAt = input.readLong(), direct = input.text(),
                    )
                }
                RawCatalog(categories, items)
            }
        } catch (_: EOFException) { null } catch (_: IOException) { null }
    }

    private fun DataOutputStream.text(value: String?) {
        if (value == null) { writeInt(-1); return }
        val bytes = value.toByteArray()
        writeInt(bytes.size)
        write(bytes)
    }

    private fun DataInputStream.text(): String? {
        val size = readInt()
        if (size < 0) return null
        return ByteArray(size).also(::readFully).toString(Charsets.UTF_8)
    }
}
