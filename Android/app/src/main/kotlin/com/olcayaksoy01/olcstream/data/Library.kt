package com.olcayaksoy01.olcstream.data

import android.content.Context
import android.content.SharedPreferences
import com.olcayaksoy01.olcstream.core.Account
import com.olcayaksoy01.olcstream.core.AccountStatus
import com.olcayaksoy01.olcstream.core.Catalog
import com.olcayaksoy01.olcstream.core.CatalogFile
import com.olcayaksoy01.olcstream.core.Details
import com.olcayaksoy01.olcstream.core.Http
import com.olcayaksoy01.olcstream.core.M3u
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.Programme
import com.olcayaksoy01.olcstream.core.RadioStation
import com.olcayaksoy01.olcstream.core.RawCatalog
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.Xtream
import java.io.File
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/** Yarım kalan film veya bölüm. Dizide `item` dizinin kendisidir. */
@Serializable
data class Progress(
    val item: MediaItem, val position: Long, val duration: Long, val watchedAt: Long,
    val season: Int? = null, val episode: Int? = null, val episodeId: Int? = null,
) {
    val fraction get() = if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f
    /** Jenerikte bırakılan bitmiş sayılır. */
    val isFinished get() = duration > 0 && position > duration * 0.95
}

enum class PlayerChoice(val title: String) { Automatic("Otomatik"), Exo("ExoPlayer"), Vlc("VLC") }
enum class ThemeMode(val title: String) { System("Cihazdaki gibi"), Light("Açık"), Dark("Koyu") }

data class Settings(
    val player: PlayerChoice = PlayerChoice.Automatic, val theme: ThemeMode = ThemeMode.System, val color: String = "mor",
    val hidesAdult: Boolean = false, val startsChannel: Boolean = true, val playsNext: Boolean = true,
    /** `null`: cihazın televizyon olup olmadığına bakılır. */
    val isTv: Boolean? = null,
)

/** Hesaplar, listeler, favoriler ve geçmiş. Uygulama boyunca tektir. */
class Library private constructor(context: Context) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val folder: File = context.filesDir
    private val vault = Vault(File(folder, "hesaplar"))
    private val preferences: SharedPreferences = context.getSharedPreferences("ayarlar", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }

    private val mutableAccounts = MutableStateFlow<List<Account>>(emptyList())
    val accounts: StateFlow<List<Account>> = mutableAccounts

    private val catalogs = MediaKind.entries.associateWith { MutableStateFlow(Catalog.Empty) }
    fun catalog(kind: MediaKind): StateFlow<Catalog> = catalogs.getValue(kind)

    /** Saklanan listeler okunana kadar doğru değildir, o sırada "hesap ekle" ekranı görünmesin diye bakılır. */
    val isReady = MutableStateFlow(false)
    val isRefreshing = MutableStateFlow(false)
    /** Hesabın adı ve son yenilemede alınan hata. */
    val problems = MutableStateFlow<Map<String, String>>(emptyMap())

    private val mutableFavorites = MutableStateFlow<List<MediaItem>>(emptyList())
    val favorites: StateFlow<List<MediaItem>> = mutableFavorites
    private val mutableRecents = MutableStateFlow<List<MediaItem>>(emptyList())
    val recentChannels: StateFlow<List<MediaItem>> = mutableRecents
    private val mutableProgress = MutableStateFlow<List<Progress>>(emptyList())
    val progress: StateFlow<List<Progress>> = mutableProgress
    private val mutableStations = MutableStateFlow<List<RadioStation>>(emptyList())
    val favoriteStations: StateFlow<List<RadioStation>> = mutableStations
    private val mutableSettings = MutableStateFlow(readSettings())
    val settings: StateFlow<Settings> = mutableSettings

    private val raw = ConcurrentHashMap<Pair<String, MediaKind>, RawCatalog>()
    private val rebuilding = Mutex()
    private var refreshing: Job? = null

    init {
        mutableFavorites.value = readList("favoriler", MediaItem.serializer())
        mutableRecents.value = readList("sonKanallar", MediaItem.serializer())
        mutableProgress.value = readList("ilerleme", Progress.serializer())
        mutableStations.value = readList("radyolar", RadioStation.serializer())
        scope.launch {
            withContext(Dispatchers.IO) {
                val stored = vault.read()?.let { decode(it, ListSerializer(Account.serializer())) }.orEmpty()
                mutableAccounts.value = stored
                coroutineScope {
                    stored.flatMap { account -> MediaKind.entries.map { account to it } }.map { (account, kind) ->
                        async { CatalogFile.read(file(account.id, kind), account.id)?.let { raw[account.id to kind] = it } }
                    }.awaitAll()
                }
            }
            rebuild()
            isReady.value = true
            refreshIfStale()
        }
    }

    // region Hesaplar

    fun newId(): String = UUID.randomUUID().toString()

    /** Hesabı denetler, listelerini alır ve kaydeder. Hesap açılmazsa hiçbir şey kaydedilmez. */
    suspend fun add(account: Account) {
        val isKnown = mutableAccounts.value.any {
            it.id != account.id && it.server == account.server && it.username == account.username && it.playlist == account.playlist
        }
        if (isKnown) throw SourceException("Bu hesap zaten ekli.")
        if (account.isXtream) Xtream(account).authenticate()
        download(account)
        mutableAccounts.update { list -> list.filter { it.id != account.id } + account }
        problems.update { it - account.id }
        saveAccounts()
        rebuild()
    }

    suspend fun importAccounts(list: List<Account>): Int {
        val known = mutableAccounts.value
        val new = list.filter { candidate -> known.none { it.id == candidate.id || (it.server == candidate.server && it.username == candidate.username && it.playlist == candidate.playlist) } }
        mutableAccounts.update { it + new }
        saveAccounts()
        refresh()
        return new.size
    }

    fun remove(account: Account) = scope.launch {
        mutableAccounts.update { list -> list.filter { it.id != account.id } }
        problems.update { it - account.id }
        mutableFavorites.update { list -> list.filter { it.account != account.id } }
        mutableRecents.update { list -> list.filter { it.account != account.id } }
        mutableProgress.update { list -> list.filter { it.item.account != account.id } }
        saveHistory()
        saveAccounts()
        withContext(Dispatchers.IO) { MediaKind.entries.forEach { raw.remove(account.id to it); file(account.id, it).delete() } }
        rebuild()
    }

    fun setHidden(account: Account, hidden: Boolean) = scope.launch {
        mutableAccounts.update { list -> list.map { if (it.id == account.id) it.copy(isHidden = hidden) else it } }
        saveAccounts()
        rebuild()
    }

    fun account(id: String): Account? = mutableAccounts.value.firstOrNull { it.id == id }

    fun count(account: Account, kind: MediaKind): Int = raw[account.id to kind]?.items?.size ?: 0

    suspend fun status(account: Account): AccountStatus = Xtream(account).authenticate()

    private suspend fun saveAccounts() = withContext(Dispatchers.IO) {
        vault.write(json.encodeToString(ListSerializer(Account.serializer()), mutableAccounts.value))
    }

    // endregion
    // region Listeler

    fun refreshIfStale() {
        val last = preferences.getLong("yenilendi", 0)
        if (System.currentTimeMillis() - last > 6 * 60 * 60 * 1000L) refresh()
    }

    fun refresh() {
        if (refreshing?.isActive == true || mutableAccounts.value.isEmpty()) return
        refreshing = scope.launch {
            isRefreshing.value = true
            try {
                val accounts = mutableAccounts.value.filter { !it.isHidden }
                val failures = coroutineScope {
                    accounts.map { account ->
                        async { account.id to try { download(account); null } catch (error: SourceException) { error.message } }
                    }.awaitAll()
                }
                problems.value = failures.mapNotNull { (id, message) -> message?.let { id to it } }.toMap()
                if (failures.any { it.second == null }) preferences.edit().putLong("yenilendi", System.currentTimeMillis()).apply()
                rebuild()
            } finally {
                isRefreshing.value = false
            }
        }
    }

    private suspend fun download(account: Account) = withContext(Dispatchers.IO) {
        if (account.playlist != null) {
            val lists = Http.fetch(account.playlist) { M3u.read(account.id, it) }
            for (kind in MediaKind.entries) keep(account, kind, lists[kind] ?: RawCatalog(emptyList(), emptyList()))
            return@withContext
        }
        val client = Xtream(account)
        // Sunucular aynı hesaptan gelen eş zamanlı istekleri sınırlayabilir, listeler sırayla alınır.
        var failure: SourceException? = null
        var succeeded = 0
        for (kind in MediaKind.entries) {
            try {
                keep(account, kind, client.catalog(kind))
                succeeded++
            } catch (error: SourceException) {
                failure = error
            }
        }
        // Yalnızca kanal satan sağlayıcıda film listesinin hata vermesi hesabı bozmaz.
        if (succeeded == 0) failure?.let { throw it }
    }

    private fun keep(account: Account, kind: MediaKind, catalog: RawCatalog) {
        // Sunucu arada boş yanıt verir, eldeki liste onunla silinmez.
        if (catalog.items.isEmpty() && raw[account.id to kind]?.items?.isNotEmpty() == true) return
        raw[account.id to kind] = catalog
        CatalogFile.write(file(account.id, kind), catalog)
    }

    private suspend fun rebuild() = rebuilding.withLock {
        withContext(Dispatchers.Default) {
            val accounts = mutableAccounts.value.filter { !it.isHidden }
            val hidesAdult = mutableSettings.value.hidesAdult
            coroutineScope {
                for ((kind, flow) in catalogs) launch {
                    flow.value = Catalog.merge(kind, accounts.mapNotNull { account -> raw[account.id to kind]?.let { account.id to it } }, hidesAdult)
                }
            }
        }
    }

    private fun file(account: String, kind: MediaKind) = File(folder, "liste-$account-${kind.name}")

    suspend fun details(item: MediaItem): Details {
        val account = account(item.account)?.takeIf { it.isXtream } ?: return Details()
        return if (item.kind == MediaKind.Series) Xtream(account).series(item.remoteId) else Xtream(account).movie(item.remoteId)
    }

    /** Yayın akışı. İlk hesap vermiyorsa kanalın öteki hesaplardaki karşılıklarına sorulur. */
    suspend fun programmes(item: MediaItem): List<Programme> {
        for (variant in catalog(MediaKind.Live).value.variants(item).take(3)) {
            val account = account(variant.account)?.takeIf { it.isXtream } ?: continue
            val list = try { Xtream(account).programmes(variant.remoteId) } catch (_: SourceException) { emptyList() }
            if (list.isNotEmpty()) return list
        }
        return emptyList()
    }

    // endregion
    // region Favoriler ve geçmiş

    fun isFavorite(item: MediaItem) = mutableFavorites.value.any { it.id == item.id }

    fun toggleFavorite(item: MediaItem) {
        mutableFavorites.update { list -> if (list.any { it.id == item.id }) list.filter { it.id != item.id } else listOf(item) + list }
        saveHistory()
    }

    fun toggleFavorite(station: RadioStation) {
        mutableStations.update { list -> if (list.any { it.id == station.id }) list.filter { it.id != station.id } else listOf(station) + list }
        saveHistory()
    }

    fun watched(channel: MediaItem) {
        mutableRecents.update { list -> (listOf(channel) + list.filter { it.id != channel.id }).take(30) }
        saveHistory()
    }

    fun watched(entry: Progress) {
        mutableProgress.update { list -> (listOf(entry) + list.filter { it.item.id != entry.item.id }).take(200) }
        saveHistory()
    }

    fun forget(entry: Progress) {
        mutableProgress.update { list -> list.filter { it.item.id != entry.item.id } }
        saveHistory()
    }

    private val historyLock = Mutex()

    private fun saveHistory() {
        scope.launch(Dispatchers.IO) {
            historyLock.withLock {
                writeList("favoriler", MediaItem.serializer(), mutableFavorites.value)
                writeList("sonKanallar", MediaItem.serializer(), mutableRecents.value)
                writeList("ilerleme", Progress.serializer(), mutableProgress.value)
                writeList("radyolar", RadioStation.serializer(), mutableStations.value)
            }
        }
    }

    private fun <T> writeList(name: String, serializer: KSerializer<T>, list: List<T>) =
        File(folder, "$name.json").writeAtomically(json.encodeToString(ListSerializer(serializer), list).toByteArray())

    private fun <T> readList(name: String, serializer: KSerializer<T>): List<T> {
        val file = File(folder, "$name.json")
        return if (file.exists()) decode(file.readText(), ListSerializer(serializer)).orEmpty() else emptyList()
    }

    private fun <T> decode(text: String, serializer: KSerializer<T>): T? =
        try { json.decodeFromString(serializer, text) } catch (_: SerializationException) { null }

    // endregion
    // region Ayarlar

    private inline fun <reified T : Enum<T>> stored(key: String, fallback: T): T =
        preferences.getString(key, null)?.let { name -> enumValues<T>().firstOrNull { it.name == name } } ?: fallback

    private fun readSettings() = Settings(
        player = stored("oynatici", PlayerChoice.Automatic), theme = stored("gorunum", ThemeMode.System),
        color = preferences.getString("renk", null) ?: "mor", hidesAdult = preferences.getBoolean("yetiskinGizli", false),
        startsChannel = preferences.getBoolean("kanalBaslat", true), playsNext = preferences.getBoolean("sonrakiBolum", true),
        isTv = if (preferences.contains("televizyon")) preferences.getBoolean("televizyon", false) else null,
    )

    fun update(change: (Settings) -> Settings) {
        val old = mutableSettings.value
        val new = change(old)
        mutableSettings.value = new
        preferences.edit().putString("oynatici", new.player.name).putString("gorunum", new.theme.name).putString("renk", new.color)
            .putBoolean("yetiskinGizli", new.hidesAdult).putBoolean("kanalBaslat", new.startsChannel).putBoolean("sonrakiBolum", new.playsNext)
            .apply { new.isTv?.let { putBoolean("televizyon", it) } }.apply()
        if (old.hidesAdult != new.hidesAdult) scope.launch { rebuild() }
    }

    // endregion

    companion object {
        @Volatile private var shared: Library? = null

        fun get(context: Context): Library = shared ?: synchronized(this) { shared ?: Library(context.applicationContext).also { shared = it } }
    }
}
