package com.olcayaksoy01.olcstream.core

import java.io.Closeable
import java.io.DataOutputStream
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.zip.Deflater
import java.util.zip.DeflaterOutputStream
import java.util.zip.Inflater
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
                for ((index, item) in catalog.items.withIndex()) {
                    Pace.rest(index)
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
            Fields(InflaterInputStream(file.inputStream(), Inflater(), 1 shl 16)).use { input ->
                if (input.int() != VERSION) return null
                // Kategori, tür ve uzantı on binlerce kayıtta yinelenir, bellekte bir kez durur.
                val shared = HashMap<String, String>()
                fun once(text: String?) = text?.let { shared.getOrPut(it) { it } }
                val categories = List(input.int()) { Category(input.text()!!, input.text()!!) }
                val items = List(input.int()) { index ->
                    Pace.rest(index)
                    MediaItem(
                        id = "$account/${input.text()}", account = account, kind = MediaKind.entries[input.byte().toInt()], name = input.text()!!,
                        artwork = input.text(), category = once(input.text())!!, remoteId = input.int(), extension = once(input.text()),
                        genre = once(input.text()), addedAt = input.long(), direct = input.text(),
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

    /** Alanları doğrudan tampondan okur. `DataInputStream` her baytta kilit alır, zayıf televizyonda açılışın yarısı orada geçerdi. */
    private class Fields(private val stream: InputStream) : Closeable {
        private var buffer = ByteArray(1 shl 16)
        private var place = 0
        private var end = 0

        private fun need(count: Int) {
            if (end - place >= count) return
            val old = buffer
            if (count > buffer.size) buffer = ByteArray(count)
            System.arraycopy(old, place, buffer, 0, end - place)
            end -= place; place = 0
            while (end < count) { val read = stream.read(buffer, end, buffer.size - end); if (read < 0) throw EOFException(); end += read }
        }

        fun byte(): Byte { need(1); return buffer[place++] }

        fun int(): Int {
            need(4)
            val at = place; place += 4
            return (buffer[at].toInt() shl 24) or ((buffer[at + 1].toInt() and 255) shl 16) or ((buffer[at + 2].toInt() and 255) shl 8) or (buffer[at + 3].toInt() and 255)
        }

        fun long(): Long { val high = int().toLong() shl 32; return high or (int().toLong() and 0xFFFFFFFFL) }

        @Suppress("DEPRECATION", "PLATFORM_CLASS_MAPPED_TO_KOTLIN")
        fun text(): String? {
            val size = int()
            if (size < 0) return null
            if (size > 1 shl 20) throw IOException("Bozuk liste")
            need(size)
            val at = place; place += size
            for (index in at until at + size) if (buffer[index] < 0) return String(buffer, at, size, Charsets.UTF_8)
            // Türkçe harfi olmayan metinde çözücüye gerek yoktur.
            return java.lang.String(buffer, 0, at, size) as String
        }

        override fun close() = stream.close()
    }
}
