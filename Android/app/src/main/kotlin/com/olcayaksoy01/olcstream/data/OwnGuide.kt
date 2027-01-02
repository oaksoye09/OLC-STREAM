package com.olcayaksoy01.olcstream.data

import com.olcayaksoy01.olcstream.core.tr

import android.content.Context
import com.olcayaksoy01.olcstream.core.GuideFile
import com.olcayaksoy01.olcstream.core.Http
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.Programme
import com.olcayaksoy01.olcstream.core.SourceException
import java.io.File
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Kullanıcının kendi yayın akışı adresleri (XMLTV). Hesabın akış vermediği kanallarda sırayla bakılır. */
class OwnGuide(context: Context, private val library: Library) {
    private val folder = context.filesDir
    private val cache = context.cacheDir
    // Adreste kullanıcı adı ve parola bulunabilir.
    private val vault = Vault(File(folder, "akislar"))
    private val mutableAddresses = MutableStateFlow<List<String>>(emptyList())
    val addresses: StateFlow<List<String>> = mutableAddresses
    /** Adresin verdiği kanal sayısı veya sorunu. */
    val notes = MutableStateFlow<Map<String, String>>(emptyMap())
    private val guides = HashMap<String, GuideFile>()
    private var work: Job? = null

    init { library.scope.launch { mutableAddresses.value = withContext(Dispatchers.IO) { vault.read() }?.lines()?.filter { it.isNotEmpty() }.orEmpty(); refreshIfStale() } }

    fun set(addresses: List<String>) {
        val isNew = addresses.any { it !in mutableAddresses.value }
        mutableAddresses.value = addresses
        guides.keys.retainAll(addresses.toSet())
        library.scope.launch(Dispatchers.IO) { vault.write(addresses.joinToString("\n")) }
        if (isNew) refreshIfStale()
    }

    private fun file(address: String) = File(cache, "akis-${address.hashCode()}")

    fun refreshIfStale(force: Boolean = false) {
        if (work?.isActive == true || mutableAddresses.value.isEmpty()) return
        val age = library.options.value.guideHours.let { if (it == 0) 24 else it } * 3_600_000L
        work = library.scope.launch {
            for (address in mutableAddresses.value) {
                val file = file(address)
                val isStale = force || System.currentTimeMillis() - file.lastModified() > age
                if (!isStale && address in guides) continue
                try {
                    val guide = withContext(Dispatchers.IO) {
                        if (isStale) Http.fetch(address) { stream -> File(cache, file.name + "-yeni").also { part -> part.outputStream().use { stream.copyTo(it) }; part.renameTo(file) } }
                        file.inputStream().use { GuideFile.read(it) }
                    }
                    guides[address] = guide
                    notes.update { it + (address to tr("{1} kanal adı", guide.programmes.size)) }
                } catch (error: SourceException) { notes.update { it + (address to error.message.orEmpty()) } } catch (_: IOException) { notes.update { it + (address to tr("Yayın akışı okunamadı.")) } }
            }
        }
    }

    fun programmes(channel: MediaItem): List<Programme> {
        val now = System.currentTimeMillis() / 1000
        return mutableAddresses.value.firstNotNullOfOrNull { guides[it]?.of(channel)?.ifEmpty { null } }.orEmpty().filter { it.end > now }.take(12)
    }
}
