package com.olcayaksoy01.olcstream.core

import java.io.File
import kotlinx.serialization.Serializable
import java.io.IOException
import java.nio.ByteBuffer

/** Bir bölümün (canlı, film, dizi) bütün hesaplardan birleşmiş, kategorilere ayrılmış ve aranabilir içeriği. */
class Catalog private constructor(
    /** Aynı adlı kategoriler birleşmiş hâlde, hesaplardaki sırayla. */
    val sections: List<Section>,
    /** Canlı kanalların ana kategorileri, ardından adı bunlara uymayanlar hesaptaki adıyla. */
    val liveSections: List<Section>,
    /** Film ve dizi türleri. Türü bilinmeyen içerik hiçbirinde yer almaz. */
    val genres: List<Section>,
    /** Son eklenenler, yeniden eskiye. */
    val newest: List<MediaItem>,
    /** Aynı serinin filmleri, aynı evrenin dizileri. */
    val series: List<FilmSeries>,
    /** Kategori adlarında geçen platformlar ve kategorileri. Binlerce adın ayıklanması uzun sürer, ekranda değil burada yapılır. */
    val platforms: Map<Platform, List<Section>>,
    private val variants: Map<String, List<MediaItem>>,
    private val byId: ItemTable,
    /** Listede görünen bütün öğeler. */
    private val listed: List<MediaItem>,
) {
    class Section(val id: String, val title: String, val items: List<MediaItem>)

    val isEmpty get() = sections.isEmpty()

    fun item(id: String): MediaItem? = byId[id]

    /** Aynı kanalın veya filmin bütün hesaplardaki karşılıkları, öğenin kendisi başta. Hiç boş olmaz. */
    fun variants(item: MediaItem): List<MediaItem> {
        val own = byId[item.id] ?: item
        return listOf(own) + variants[item.id].orEmpty().filter { it.id != item.id }
    }

    /** Listede bu öğenin yerine görünen öğe. */
    fun listed(item: MediaItem): MediaItem = variants[item.id]?.first() ?: item

    /** Listeler baştan kurulmadan yalnızca yeni eklenenler değişir. Aynı adlının ekranda duran hâli yerinde kalır. */
    fun withNewest(fresh: List<MediaItem>): Catalog {
        val all = (newest + fresh).distinctBy { it.id }.distinctBy { item -> ProviderTitle.of(item.name).let { it.name.titleKey to it.year } }.sortedByDescending { it.addedAt }.take(60)
        return if (all == newest) this else Catalog(sections, liveSections, genres, all, series, platforms, variants, byId, listed)
    }

    /** Bütün kelimeleri içeren öğeler. Büyük harf ve aksan farkı gözetilmez. */
    fun search(query: String, limit: Int = 200): List<MediaItem> {
        val words = query.searchKey.split(' ').filter { it.isNotEmpty() }
        if (words.isEmpty()) return emptyList()
        return listed.asSequence().filter { item -> words.all { item.name.hasKey(it) } }.take(limit).toList()
    }

    companion object {
        val Empty = Catalog(emptyList(), emptyList(), emptyList(), emptyList(), emptyList(), emptyMap(), emptyMap(), ItemTable(emptyList()), emptyList())

        /** Listeler okunurken ana sayfada görünecek kadarı. `isEmpty` doğrudur, öteki sayfalar listeyi bekler. */
        fun preview(front: Front) = Catalog(emptyList(), emptyList(), emptyList(), front.newest, emptyList(), front.platforms.associateWith { emptyList() }, emptyMap(), ItemTable(front.newest), emptyList())

        fun merge(kind: MediaKind, sources: List<Pair<String, RawCatalog>>, hidesAdult: Boolean = false, only: Set<String>? = null, hidden: Set<String> = emptySet(), order: List<String> = emptyList()) =
            Gathered.of(kind, sources.asSequence(), hidesAdult, only, hidden, order).full()

        internal fun build(kind: MediaKind, names: Map<String, String>, items: List<MediaItem>, order: List<String>, isQuick: Boolean, notes: File? = null): Catalog {
            if (items.isEmpty()) return Empty
            val isLive = kind == MediaKind.Live
            // Adları ayıklamak işin en uzun yeridir. Her ad bir kez ayıklanır, ondan yalnızca özetler kalır.
            val digests = if (isQuick) null else Digests.of(items, names, notes) { if (isLive) channelDigests(items, names) else titleDigests(items) }
            val variants = if (digests == null) emptyMap() else if (isLive) sameChannels(items, digests) else sameTitles(items, digests)
            /** Aynı kanal veya film listede bir kez ve grubun en iyi üyesiyle görünür: birinci hesapta SD olan kanalın öteki hesaptaki hâli. */
            fun once(list: List<MediaItem>): List<MediaItem> {
                if (variants.isEmpty()) return list
                val seen = HashSet<String>()
                return list.mapNotNull { item -> val group = variants[item.id] ?: return@mapNotNull item; group.first().takeIf { seen.add(it.id) } }
            }
            Pace.rest(0)
            val sections = items.groupBy { it.category }.let { grouped ->
                (names.keys + UNCATEGORIZED).mapNotNull { id -> grouped[id]?.let { Section(id, names[id]?.sharedCategoryName ?: "Diğer", once(it)) } }
            }
            Pace.rest(0)
            val listed = once(items)
            val places = order.withIndex().associate { it.value to it.index }
            fun arranged(list: List<Section>) = if (places.isEmpty()) list else list.sortedBy { places[it.id] ?: Int.MAX_VALUE }
            val own = arranged(sections)
            /** Türü ve ana kategorisi, grubun hesaptaki ilk üyesinden anlaşılır. */
            val first = if (variants.isEmpty()) items else HashSet<String>().let { seen -> items.filter { item -> variants[item.id]?.let { seen.add(it.first().id) } ?: true } }
            fun best(list: List<MediaItem>) = if (variants.isEmpty()) list else list.map { variants[it.id]?.first() ?: it }
            Pace.rest(0)
            return Catalog(
                sections = own,
                liveSections = if (isLive) arranged(liveSections(first, names).map { Section(it.id, it.title, best(it.items)) }) else emptyList(),
                genres = if (isLive) emptyList() else genres(first, names),
                newest = newest(first),
                series = if (isLive || isQuick) emptyList() else buildList {
                    digests!!.series.groups { group -> addAll(FilmSeries.all(once(group.map(items::get)))) }
                }.sortedWith(FilmSeries.order),
                platforms = if (isLive) emptyMap() else buildMap<Platform, MutableList<Section>> {
                    for (section in own) for (platform in Platform.all(section.title)) getOrPut(platform) { ArrayList() } += section
                },
                variants = variants,
                byId = ItemTable(items),
                listed = listed,
            )
        }

        internal fun newest(items: List<MediaItem>): List<MediaItem> {
            val dates = LongArray(items.size) { items[it].addedAt }.also { it.sort() }
            val limit = maxOf(1L, if (dates.size > 60) dates[dates.size - 60] else 1L)
            return items.filter { it.addedAt >= limit }.sortedByDescending { it.addedAt }.take(60)
        }

        private fun liveSections(items: List<MediaItem>, names: Map<String, String>): List<Section> {
            val placed = names.mapValues { (_, name) -> LiveGroup.candidates(name).singleOrNull() }
            val shared = HashMap<LiveGroup, MutableList<MediaItem>>()
            val own = LinkedHashMap<String, Pair<String, MutableList<MediaItem>>>()
            for (item in items) {
                // Hesabın kategorisi türü anlatıyorsa kanal orada kalır. Kategorisi yoksa adına bakılır.
                val group = if (item.category == UNCATEGORIZED) LiveGroup.ofChannel(item.name) else placed[item.category]
                if (group != null) {
                    shared.getOrPut(group) { ArrayList() } += item
                } else {
                    val name = names[item.category]
                    val key = name?.sharedCategoryKey ?: item.category
                    own.getOrPut(key) { (name?.sharedCategoryName ?: "Kanallar") to ArrayList() }.second += item
                }
            }
            return LiveGroup.entries.mapNotNull { group -> shared[group]?.let { Section(group.name, group.title, it) } } +
                own.map { (key, section) -> Section("kategori:$key", section.first, section.second) }
        }

        private fun genres(items: List<MediaItem>, names: Map<String, String>): List<Section> {
            val fromCategory = names.mapValues { (_, name) -> Genre.all(name) }
            val byGenre = java.util.EnumMap<Genre, MutableList<MediaItem>>(Genre::class.java)
            for (item in items) {
                val own = item.genre?.let(Genre::all).orEmpty().ifEmpty { fromCategory[item.category].orEmpty() }
                for (genre in own) byGenre.getOrPut(genre) { ArrayList() } += item
            }
            return byGenre.map { (genre, list) -> Section(genre.name, genre.title, list) }
        }

        /** Aynı adı taşıyan kanallar. Adında SD yazanlar sona kalır, 4K olanlar başa gelmez: her telefonda akıcı oynamaz. */
        private fun sameChannels(items: List<MediaItem>, digests: Digests): Map<String, List<MediaItem>> {
            val result = HashMap<String, List<MediaItem>>()
            digests.names.groups { group ->
                val (low, good) = group.map(items::get).partition { it.quality == StreamQuality.Standard }
                val sorted = good + low
                for (item in sorted) result[item.id] = sorted
            }
            return result
        }

        private fun channelDigests(items: List<MediaItem>, names: Map<String, String>): Digests {
            val countries = names.mapValues { it.value.countryPrefix }
            val filmOnly = names.filterValues { LiveGroup.candidates(it) == listOf(LiveGroup.Movies) }.keys
            return Digests(LongArray(items.size) { index ->
                Pace.rest(index)
                val item = items[index]
                val key = item.name.channelKey ?: return@LongArray 0
                val account = if (item.category in filmOnly && LiveGroup.isMadeByProvider(item.name)) item.account else ""
                "${countries[item.category].orEmpty()}|$account|$key".digest()
            }, LongArray(0), ShortArray(0))
        }

        /** Hesaplardaki aynı film ve diziler. Yıllar bir yıldan fazla ayrıysa aynı adlı başka yapımlardır. */
        private fun titleDigests(items: List<MediaItem>): Digests {
            val series = LongArray(items.size)
            val years = ShortArray(items.size)
            val keys = LongArray(items.size) { index ->
                Pace.rest(index)
                val title = ProviderTitle.of(items[index].name)
                years[index] = (title.year ?: 0).toShort()
                series[index] = FilmSeries.key(items[index], title).let { if (it.isEmpty()) 0 else it.digest() }
                title.name.titleKey.let { if (it.isEmpty()) 0 else it.digest() }
            }
            return Digests(keys, series, years)
        }

        private fun sameTitles(items: List<MediaItem>, digests: Digests): Map<String, List<MediaItem>> {
            val years = digests.years
            val result = HashMap<String, List<MediaItem>>()
            digests.names.groups { entries ->
                val (dated, undated) = entries.partition { years[it] > 0 }
                val groups = ArrayList<MutableList<Int>>()
                var last = -10
                for (index in dated.sortedBy { years[it] }) {
                    val year = years[index].toInt()
                    if (groups.isNotEmpty() && year - last <= 1) groups.last() += index else groups += mutableListOf(index)
                    last = year
                }
                // Yılı yazmayan, ancak tek bir yapım varsa onunla birleşir.
                if (groups.size == 1) groups[0] += undated else if (undated.isNotEmpty()) groups += undated.toMutableList()
                for (group in groups) if (group.size > 1) { val same = group.map(items::get); for (item in same) result[item.id] = same }
            }
            return result
        }
    }
}

/** Bir bölümün ana sayfadaki yüzü. Küçük bir dosyada durur, açılışta hemen okunur. */
@Serializable
data class Front(val newest: List<MediaItem> = emptyList(), val platforms: Set<Platform> = emptySet())

/** Hesapların tek listede toplanmış, henüz birleştirilmemiş içeriği. Yüz binlerce kayıt olabilir, televizyonun belleği buna göre hesaplanır. */
class Gathered private constructor(private val kind: MediaKind, private val names: Map<String, String>, private val items: List<MediaItem>, private val order: List<String>) {
    /** Yalnızca kategoriler ve yeniler. Aynı adlıları birleştirmek ve serileri bulmak televizyonda uzun sürer, ekran onları beklemez. */
    fun quick(): Catalog = Catalog.build(kind, names, items, order, isQuick = true)

    fun newest(): List<MediaItem> = Catalog.newest(items)

    /** `notes` verilirse adlardan çıkarılanlar oraya yazılır, liste değişmedikçe sonraki açılışta yeniden çıkarılmaz. */
    fun full(notes: File? = null): Catalog = Catalog.build(kind, names, items, order, isQuick = false, notes)

    companion object {
        /** `sources` sırayla istenir, hepsi aynı anda bellekte durmaz. */
        fun of(kind: MediaKind, sources: Sequence<Pair<String, RawCatalog>>, hidesAdult: Boolean = false, /** Çocuk modunda görünecek kategoriler. */ only: Set<String>? = null,
               hidden: Set<String> = emptySet(), /** Kullanıcının dizdiği kategoriler, kalanlar arkalarından gelir. */ order: List<String> = emptyList()): Gathered {
            val names = LinkedHashMap<String, String>()
            val items = ArrayList<MediaItem>()
            for ((account, raw) in sources) {
                val merged = HashMap<String, String>()
                val skipped = HashSet<String>()
                for (category in raw.categories) {
                    val id = category.name.categoryKey ?: "$account/${category.id}"
                    if ((hidesAdult && category.name.isAdultCategory) || id in hidden || (only != null && id !in only)) { skipped += category.id; continue }
                    merged[category.id] = id
                    names.putIfAbsent(id, category.name)
                }
                // Sunucu aynı içeriği birkaç kategoride verebilir, listede aynı kimlik iki kez olamaz. Kimlik hesapla başlar, hesaplar arasında yinelenmez.
                val known = IdSet(raw.items)
                items.ensureCapacity(items.size + raw.items.size)
                for ((index, item) in raw.items.withIndex()) {
                    Pace.rest(index)
                    if (item.category in skipped || (only != null && item.category !in merged) || !known.add(index)) continue
                    val category = merged[item.category] ?: UNCATEGORIZED
                    items += if (category == item.category) item else item.copy(category = category)
                }
            }
            return Gathered(kind, names, items, order)
        }
    }
}

/** Kimliği daha önce geçen öğeleri ayırır. Yüz binlerce kayıtta sözlük kurulmaz, bellek temizliği gezinmeyi bölmesin. */
private class IdSet(private val items: List<MediaItem>) {
    private val slots = IntArray((Integer.highestOneBit(maxOf(items.size, 1)) * 4)) { -1 }

    fun add(index: Int): Boolean {
        val id = items[index].id
        val hash = id.hashCode() * -0x61c88647
        var slot = (hash xor (hash ushr 16)) and (slots.size - 1)
        while (slots[slot] >= 0) { if (items[slots[slot]].id == id) return false; slot = (slot + 1) and (slots.size - 1) }
        slots[slot] = index
        return true
    }
}

/** Kimliğinden öğeyi bulur. Öğe başına birkaç bayt tutar, sözlük onlarca bayt tutardı. */
class ItemTable(private val items: List<MediaItem>) {
    private val slots = IntArray((Integer.highestOneBit(maxOf(items.size, 1)) * 4)) { -1 }

    init { for (index in items.indices) { var slot = place(items[index].id); while (slots[slot] >= 0) slot = (slot + 1) and (slots.size - 1); slots[slot] = index } }

    private fun place(id: String): Int { val hash = id.hashCode() * -0x61c88647; return (hash xor (hash ushr 16)) and (slots.size - 1) }

    operator fun get(id: String): MediaItem? {
        var slot = place(id)
        while (slots[slot] >= 0) { val item = items[slots[slot]]; if (item.id == id) return item; slot = (slot + 1) and (slots.size - 1) }
        return null
    }
}

/** Adların özetleri: aynı adlıları ve serileri bulmaya yeter. Zayıf televizyonda yüz binlerce adı ayıklamak yarım dakika sürer. */
internal class Digests(val names: LongArray, val series: LongArray, val years: ShortArray) {
    companion object {
        /** Ad ayıklama kuralları değişince artırılır, eski özetler atılır. */
        private const val VERSION = 1L

        inline fun of(items: List<MediaItem>, categories: Map<String, String>, file: File?, make: () -> Digests): Digests {
            if (file == null) return make()
            var stamp = VERSION * 31 + categories.hashCode()
            for (item in items) { stamp = stamp * 1_000_003 + item.name.hashCode(); stamp = stamp * 31 + item.category.hashCode(); stamp = stamp * 31 + item.account.hashCode() }
            return read(file, stamp) ?: make().also { it.write(file, stamp) }
        }

        fun read(file: File, stamp: Long): Digests? = try {
            val data = ByteBuffer.wrap(file.readBytes())
            if (data.remaining() < 20 || data.long != stamp) null else {
                val (names, series, years) = List(3) { data.int }
                if (data.remaining() != (names + series) * 8 + years * 2) null
                else Digests(LongArray(names) { data.long }, LongArray(series) { data.long }, ShortArray(years) { data.short })
            }
        } catch (_: IOException) { null }
    }

    fun write(file: File, stamp: Long) {
        val data = ByteBuffer.allocate(20 + (names.size + series.size) * 8 + years.size * 2).putLong(stamp).putInt(names.size).putInt(series.size).putInt(years.size)
        names.forEach(data::putLong); series.forEach(data::putLong); years.forEach(data::putShort)
        try { file.writeBytes(data.array()) } catch (_: IOException) { file.delete() }
    }
}

/** Metnin 64 bitlik özeti. Yüz binlerce anahtarı saklamak yerine özetleri karşılaştırılır. */
internal fun String.digest(): Long { var hash = -0x340d631b7bdddcdbL; for (character in this) hash = (hash xor character.code.toLong()) * 0x100000001b3L; return hash }

/** Özeti aynı olanların sıraları, her kümenin içinde küçükten büyüğe. 0 sayılmaz, tek kalanlar verilmez. */
internal inline fun LongArray.groups(use: (IntArray) -> Unit) {
    val sorted = copyOf().also { it.sort() }
    // Yinelenen özetler azdır, yalnızca onların sıraları tutulur.
    val repeated = HashMap<Long, IntArray>()
    var index = 0
    while (index < sorted.size) {
        var end = index + 1
        while (end < sorted.size && sorted[end] == sorted[index]) end++
        if (end - index > 1 && sorted[index] != 0L) repeated[sorted[index]] = IntArray(end - index + 1)
        index = end
    }
    for (place in indices) repeated[this[place]]?.let { it[1 + it[0]++] = place }
    for (group in repeated.values) use(group.copyOfRange(1, group.size))
}
