package com.olcayaksoy01.olcstream.core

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
    private val byId: Map<String, MediaItem>,
    private val searchable: List<Pair<String, MediaItem>>,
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

    /** Bütün kelimeleri içeren öğeler. Büyük harf ve aksan farkı gözetilmez. */
    fun search(query: String, limit: Int = 200): List<MediaItem> {
        val words = query.searchKey.split(' ').filter { it.isNotEmpty() }
        if (words.isEmpty()) return emptyList()
        return searchable.asSequence().filter { (key, _) -> words.all { it in key } }.map { it.second }.take(limit).toList()
    }

    companion object {
        val Empty = Catalog(emptyList(), emptyList(), emptyList(), emptyList(), emptyList(), emptyMap(), emptyMap(), emptyMap(), emptyList())

        fun merge(kind: MediaKind, sources: List<Pair<String, RawCatalog>>, hidesAdult: Boolean = false, /** Çocuk modunda görünecek kategoriler. */ only: Set<String>? = null,
                  hidden: Set<String> = emptySet(), /** Kullanıcının dizdiği kategoriler, kalanlar arkalarından gelir. */ order: List<String> = emptyList(),
                  /** Yalnızca kategoriler ve yeniler. Aynı adlıları birleştirmek ve serileri bulmak televizyonda uzun sürer, ekran onları beklemez. */
                  isQuick: Boolean = false): Catalog {
            /** Adları ayıklamak işin en uzun yeridir, her ad bir kez ayıklanır. */
            val parsed = HashMap<String, ProviderTitle>()
            fun title(item: MediaItem) = parsed.getOrPut(item.name) { ProviderTitle.of(item.name) }
            val names = LinkedHashMap<String, String>()
            val items = ArrayList<MediaItem>(sources.sumOf { it.second.items.size })
            val known = HashSet<String>()
            for ((account, raw) in sources) {
                val merged = HashMap<String, String>()
                val skipped = HashSet<String>()
                for (category in raw.categories) {
                    val id = category.name.categoryKey ?: "$account/${category.id}"
                    if ((hidesAdult && category.name.isAdultCategory) || id in hidden || (only != null && id !in only)) { skipped += category.id; continue }
                    merged[category.id] = id
                    names.putIfAbsent(id, category.name)
                }
                for (item in raw.items) {
                    // Sunucu aynı içeriği birkaç kategoride verebilir, listede aynı kimlik iki kez olamaz.
                    if (item.category in skipped || (only != null && item.category !in merged) || !known.add(item.id)) continue
                    items += item.copy(category = merged[item.category] ?: UNCATEGORIZED)
                }
            }
            if (items.isEmpty()) return Empty
            val variants = if (isQuick) emptyMap() else if (kind == MediaKind.Live) sameChannels(items, names) else sameTitles(items, ::title)
            /** Aynı kanal veya film listede bir kez görünür. */
            fun once(list: List<MediaItem>): List<MediaItem> {
                val seen = HashSet<String>()
                return list.filter { seen.add(variants[it.id]?.first()?.id ?: it.id) }
            }
            /** Satırda grubun en iyi üyesi görünür: birinci hesapta SD olan kanalın öteki hesaptaki hâli. */
            fun shown(list: List<MediaItem>) = list.map { variants[it.id]?.first() ?: it }
            val grouped = items.groupBy { it.category }
            val sections = (names.keys + UNCATEGORIZED).mapNotNull { id ->
                grouped[id]?.let { Section(id, names[id]?.sharedCategoryName ?: "Diğer", shown(once(it))) }
            }
            val listed = once(items)
            val places = order.withIndex().associate { it.value to it.index }
            fun arranged(list: List<Section>) = if (places.isEmpty()) list else list.sortedBy { places[it.id] ?: Int.MAX_VALUE }
            return Catalog(
                sections = arranged(sections),
                liveSections = if (kind == MediaKind.Live) arranged(liveSections(listed, names).map { Section(it.id, it.title, shown(it.items)) }) else emptyList(),
                genres = if (kind == MediaKind.Live) emptyList() else genres(listed, names),
                newest = listed.filter { it.addedAt > 0 }.sortedByDescending { it.addedAt }.take(60),
                series = if (kind == MediaKind.Live || isQuick) emptyList() else FilmSeries.all(shown(listed), ::title),
                platforms = if (kind == MediaKind.Live) emptyMap() else buildMap<Platform, MutableList<Section>> {
                    for (section in arranged(sections)) for (platform in Platform.all(section.title)) getOrPut(platform) { ArrayList() } += section
                },
                variants = variants,
                byId = items.associateBy { it.id },
                searchable = if (isQuick) emptyList() else shown(listed).map { it.name.searchKey to it },
            )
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
        private fun sameChannels(items: List<MediaItem>, names: Map<String, String>): Map<String, List<MediaItem>> {
            val countries = names.mapValues { it.value.countryPrefix }
            val filmOnly = names.filterValues { LiveGroup.candidates(it) == listOf(LiveGroup.Movies) }.keys
            return group(items) { item ->
                val key = item.name.channelKey ?: return@group null
                val account = if (item.category in filmOnly && LiveGroup.isMadeByProvider(item.name)) item.account else ""
                "${countries[item.category].orEmpty()}|$account|$key"
            }.values.flatMap { group ->
                val (low, good) = group.partition { it.quality == StreamQuality.Standard }
                (good + low).let { sorted -> sorted.map { it.id to sorted } }
            }.toMap()
        }

        /** Hesaplardaki aynı film ve diziler. Yıllar bir yıldan fazla ayrıysa aynı adlı başka yapımlardır. */
        private fun sameTitles(items: List<MediaItem>, title: (MediaItem) -> ProviderTitle): Map<String, List<MediaItem>> {
            val result = HashMap<String, List<MediaItem>>()
            for (entries in group(items) { title(it).name.titleKey.ifEmpty { null } }.values) {
                val (dated, undated) = entries.partition { title(it).year != null }
                val groups = ArrayList<MutableList<MediaItem>>()
                var last = Int.MIN_VALUE
                for (item in dated.sortedBy { title(it).year }) {
                    val year = title(item).year!!
                    if (groups.isNotEmpty() && year - last <= 1) groups.last() += item else groups += mutableListOf(item)
                    last = year
                }
                // Yılı yazmayan, ancak tek bir yapım varsa onunla birleşir.
                if (groups.size == 1) groups[0] += undated else if (undated.isNotEmpty()) groups += undated.toMutableList()
                for (group in groups) if (group.size > 1) for (item in group) result[item.id] = group
            }
            return result
        }

        private fun group(items: List<MediaItem>, key: (MediaItem) -> String?): Map<String, List<MediaItem>> {
            val groups = LinkedHashMap<String, MutableList<MediaItem>>()
            for (item in items) groups.getOrPut(key(item) ?: continue) { ArrayList(1) } += item
            return groups.filterValues { it.size > 1 }
        }
    }
}
