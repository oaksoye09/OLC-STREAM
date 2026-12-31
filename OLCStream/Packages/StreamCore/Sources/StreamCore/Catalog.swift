import Foundation

/// Bir bölümün (canlı, film, dizi) kategorilere ayrılmış ve aranabilir içeriği.
public struct Catalog: Sendable {
    public struct Section: Identifiable, Sendable {
        public var id: String { category.id }
        public let category: MediaCategory
        public let items: [MediaItem]
    }

    public struct GenreGroup: Identifiable, Sendable {
        public var id: Genre { genre }
        public let genre: Genre
        public let items: [MediaItem]
    }

    public struct PlatformGroup: Identifiable, Sendable {
        public var id: Platform { platform }
        public let platform: Platform
        public let items: [MediaItem]
    }

    public struct LiveSection: Identifiable, Sendable {
        /// Ortak kategoride türün adı, hesabın kendi kategorisinde adının anahtarı.
        public let id: String
        /// Ortak kategori: "Ulusal", "Spor". Adı bunlardan birine uymayan kategori kendi adıyla listelenir ve `other` olur.
        public let title: String
        public let group: LiveGroup
        public let sections: [Section]

        /// Alttaki kategorilerin bütün kanalları tek listede, `items` sırasıyla. Aynı kanal bir kez görünür.
        public let channels: [MediaItem]
        /// Film ve dizide `channels`ın bölümleri, sırasıyla: sinema kanalları, film adlılar, oyuncular, diziler. Ötekilerde tek bölümdür.
        public let parts: [[MediaItem]]

        init(_ group: LiveGroup, sections: [Section], parts: [[MediaItem]]) {
            (id, title, self.group) = (group.rawValue, group.rawValue, group)
            (self.sections, self.parts, channels) = (sections, parts, parts.flatMap { $0 })
        }

        init(id: String, title: String, sections: [Section], channels: [MediaItem]) {
            (self.id, self.title, group) = ("kategori:" + id, title, .other)
            (self.sections, self.parts, self.channels) = (sections, [channels], channels)
        }
    }

    public static let uncategorizedID = "_diger"

    /// Sunucudaki sırayla, boş olmayan kategoriler.
    public let sections: [Section]
    /// Film ve diziler için türler. Bir içerik birden fazla türde yer alabilir, türü bilinmeyen hiçbirinde yer almaz.
    public let genres: [GenreGroup]
    /// Film ve diziler için, adı bir platformu anan kategorilerin içeriği.
    public let platforms: [PlatformGroup]
    /// Canlı kanallar için ana kategoriler, her birinin altında hesabın kendi kategorileri.
    public let liveSections: [LiveSection]
    /// Hesabın verdiği tarihe göre en son eklenenler, yeniden eskiye.
    public let newest: [MediaItem]
    private let searchable: [(key: String, item: MediaItem)]
    /// Hesaplardaki film ve dizilerin adları, bütün gün aynı yapımı oynatan kanalları tanımak için.
    let filmNames: Set<String>
    private let itemsByID: [String: MediaItem]
    private let variantsByID: [String: [MediaItem]]
    /// Listede gizlenen öğenin yerine görünen öğe.
    private let listedByID: [String: MediaItem]

    /// `rows` içindeki her grup listede tek öğe olarak, grubun ilk üyesiyle görünür.
    /// `variants`, aynı kanalın bütün kategorilerdeki karşılıklarıdır.
    public init(
        categories: [MediaCategory], items: [MediaItem], rows: [[MediaItem]] = [], variants: [[MediaItem]] = [],
        seriesGenres: SeriesGenres = SeriesGenres(), onlySections: Bool = false, films: Set<String> = [],
        series: Set<String> = []
    ) {
        filmNames = films
        itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let variantsByID = Dictionary(
            variants.flatMap { group in group.map { ($0.id, group) } }, uniquingKeysWith: { first, _ in first })
        self.variantsByID = variantsByID
        // Film ve dizilerde ortak olanlar öne alınır. Kanallar hesabın sırasında kalır.
        func mixed(_ items: [MediaItem]) -> [MediaItem] {
            guard items.first?.kind != .live else { return items }
            return items.mixed { item in variantsByID[item.id].map { Set($0.map(\.sourceID)).count } ?? 1 }
        }
        /// Farklı kategorilerdeki karşılıklardan yalnızca ilki kalır.
        func onePerTitle(_ items: [MediaItem]) -> [MediaItem] {
            guard !variantsByID.isEmpty else { return items }
            var seen = Set<String>()
            return items.filter { seen.insert(variantsByID[$0.id]?.first?.id ?? $0.id).inserted }
        }
        let listed = Dictionary(
            rows.flatMap { row in row.dropFirst().map { ($0.id, row[0]) } }, uniquingKeysWith: { first, _ in first })
        listedByID = listed
        // Sunucu aynı içeriği birkaç kategoride verebilir. Bir listede aynı kimlik iki kez olursa ızgarada yeri boş kalır.
        let repeats = itemsByID.count < items.count
        func once(_ items: [MediaItem]) -> [MediaItem] {
            guard repeats else { return items }
            var seen = Set<String>(minimumCapacity: items.count)
            return items.filter { seen.insert($0.id).inserted }
        }
        let isLive = items.first?.kind == .live
        /// Hesapların ve kanallarının verildiği sıra, listede gizlenen karşılıklar da içinde.
        let positions = Dictionary(isLive ? items.enumerated().map { ($1.id, $0) } : [], uniquingKeysWith: { first, _ in first })
        let items = listed.isEmpty ? items : items.filter { listed[$0.id] == nil }

        var seen = Set<String>()
        let categories = categories.filter { seen.insert($0.id).inserted }
        let grouped = Dictionary(grouping: items) {
            seen.contains($0.categoryID) ? $0.categoryID : Self.uncategorizedID
        }
        sections = (categories.filter { $0.id != Self.uncategorizedID }
            + [MediaCategory(id: Self.uncategorizedID, name: "Diğer")])
            .compactMap { category in
                grouped[category.id].map { Section(category: category, items: mixed(once($0))) }
            }

        // Birleştirilecek hesap listesinin yalnızca kategorileri okunur, kalanı boşuna hazırlanmaz.
        if onlySections {
            genres = []
            platforms = []
            liveSections = []
            newest = []
            searchable = []
            return
        }

        var byGenre: [Genre: [MediaItem]] = [:]
        for section in sections {
            let sectionGenres = Genre.all(in: section.category.name)
            for item in section.items where item.kind != .live {
                var genres = item.genres.isEmpty ? sectionGenres : item.genres
                if item.kind == .series {
                    genres += sectionGenres.filter(SeriesGenres.missing.contains) + seriesGenres.genres(of: item.name)
                }
                for genre in Set(genres) {
                    byGenre[genre, default: []].append(item)
                }
            }
        }
        genres = Genre.allCases.compactMap { genre in byGenre[genre].map { GenreGroup(genre: genre, items: mixed(onePerTitle(once($0)))) } }

        var byPlatform: [Platform: [MediaItem]] = [:]
        for section in sections where section.items.first?.kind != .live {
            for platform in Platform.all(in: section.category.name) {
                byPlatform[platform, default: []] += section.items
            }
        }
        platforms = Platform.allCases.compactMap { platform in
            byPlatform[platform].map { PlatformGroup(platform: platform, items: mixed(onePerTitle(once($0)))) }
        }

        let candidates = Dictionary(uniqueKeysWithValues: sections.map { section in
            (section.id, isLive ? LiveGroup.candidates(categoryName: section.category.name) : [])
        })
        let adult = Set(isLive ? sections.filter { LiveGroup.isAdult($0.category.name) }.map(\.id) : [])
        func sectionID(_ item: MediaItem) -> String { seen.contains(item.categoryID) ? item.categoryID : Self.uncategorizedID }
        /// Adından anlaşılan tür. Adı hesaptaki bir filmin veya dizinin adıysa film kanalıdır.
        func named(_ item: MediaItem) -> LiveGroup? {
            LiveGroup(channelName: item.name) ?? (!films.isEmpty && item.name.filmKeys.contains(where: films.contains) ? .movies : nil)
        }
        // Adı bir şey söylemeyen kategorinin tanınan kanalları çoğunlukla film kanalıysa ötekiler de öyledir.
        let filmSections = Set(sections.filter { section in
            guard isLive, section.id != Self.uncategorizedID, candidates[section.id]?.isEmpty == true, !adult.contains(section.id) else { return false }
            let known = section.items.compactMap(named)
            let count = known.count { $0 == .movies }
            return count >= 3 && count * 2 > known.count && count * 4 >= section.items.count
        }.map(\.id))
        let filmBrands = LiveGroup.filmBrands(in: sections.first { isLive && $0.id == Self.uncategorizedID }?.items.map(\.name) ?? [])
        /// Hesabın kanalı koyduğu kategorinin türü. İçinde ne varsa orada kalır. Kategori tek bir türü anlatmıyorsa boştur.
        func placed(_ item: MediaItem) -> LiveGroup? {
            guard let own = candidates[sectionID(item)], own.count == 1 else { return nil }
            return own[0]
        }
        /// Aynı kanalın sırada en önde duran, türü belli karşılığı.
        func leading(_ item: MediaItem) -> (position: Int, group: LiveGroup)? {
            var best: (position: Int, group: LiveGroup)?
            for variant in variantsByID[item.id] ?? [item] {
                guard let position = positions[variant.id], position < best?.position ?? .max,
                    let group = placed(variant), group != .abroad, group != .radio
                else { continue }
                best = (position, group)
            }
            return best
        }
        /// Hesaplar aynı kanalı farklı türlere koyduysa sırada önde olan hesabın dediği olur.
        func agreed(_ item: MediaItem, placed own: LiveGroup) -> LiveGroup {
            guard own != .abroad, own != .radio, variantsByID[item.id] != nil else { return own }
            return leading(item)?.group ?? own
        }
        /// Kanalın ortak kategorisi. Hesabın kategorisi bunlardan birine uymuyorsa boştur, kanal o kategoride kalır.
        func group(of item: MediaItem) -> LiveGroup? {
            if let placed = placed(item) { return agreed(item, placed: placed) }
            let id = sectionID(item)
            if filmSections.contains(id) { return .movies }
            guard id == Self.uncategorizedID else { return nil }
            return named(item) ?? (LiveGroup.brand(of: item.name).map(filmBrands.contains) == true ? .movies : nil)
        }
        var channels: [LiveGroup: [MediaItem]] = [:]
        var ownChannels: [String: [MediaItem]] = [:]
        for item in isLive ? items : [] {
            if let group = group(of: item) { channels[group, default: []].append(item) } else { ownChannels[sectionID(item), default: []].append(item) }
        }
        let byGroup = Dictionary(grouping: isLive ? sections : []) { section -> LiveGroup? in
            filmSections.contains(section.id) ? .movies : candidates[section.id].flatMap { $0.count == 1 ? $0[0] : nil }
        }
        let categoryNames = Dictionary(uniqueKeysWithValues: isLive ? sections.map { ($0.id, $0.category.name) } : [])
        let shared = LiveGroup.allCases.compactMap { group -> LiveSection? in
            guard let channels = channels[group] else { return nil }
            // Her kategoride önce ilk hesabın kanalları kendi sırasıyla, sonra ötekilerde fazladan olanlar. Radyolar alfabetik.
            let ordered = group == .radio ? channels.sortedByChannelName : channels.map { item in
                (item: item, position: leading(item).flatMap { $0.group == group ? $0.position : nil } ?? positions[item.id] ?? .max)
            }
            .enumerated()
            .sorted { ($0.element.position, $0.offset) < ($1.element.position, $1.offset) }
            .map(\.element.item)
            let listed = onePerTitle(once(ordered))
            var parts = [listed]
            if group == .sport {
                // beIN Sports 1, 2, 3 en başta, öteki beIN'ler arkasında. Kendi içlerinde yine hesapların sırasıyla.
                let ranked = Dictionary(grouping: listed) { LiveGroup.beinRank($0.name) }
                parts = [ranked.keys.sorted().flatMap { ranked[$0] ?? [] }]
            } else if group == .movies {
                let byPart = Dictionary(grouping: listed) {
                    FilmPart(channel: $0.name, category: categoryNames[sectionID($0)] ?? "", films: films, series: series)
                }
                parts = FilmPart.allCases.compactMap { byPart[$0] }
            }
            return LiveSection(group, sections: byGroup[group] ?? [], parts: parts)
        }
        // Kalan kategoriler hesaptaki adıyla. "TR: Tabii" ile "TABII HD" tek kategori olur.
        var ownKeys: [String] = []
        var ownSections: [String: [Section]] = [:]
        for section in isLive ? sections : [] where ownChannels[section.id] != nil {
            let key = section.category.name.sharedCategoryKey ?? section.id
            if ownSections[key] == nil { ownKeys.append(key) }
            ownSections[key, default: []].append(section)
        }
        liveSections = shared + ownKeys.map { key in
            let sections = ownSections[key] ?? []
            let channels = sections.flatMap { ownChannels[$0.id] ?? [] }.sorted { (positions[$0.id] ?? .max) < (positions[$1.id] ?? .max) }
            let name = sections.first.map { $0.id == Self.uncategorizedID ? "Kategorisiz" : $0.category.name.sharedCategoryName }
            return LiveSection(id: key, title: name ?? key, sections: sections, channels: onePerTitle(once(channels)))
        }

        let listedOnce = once(items)
        // Aynı film birkaç hesapta varsa en yenisi yeter.
        var names = Set<String>()
        var newest: [MediaItem] = []
        let dated = listedOnce.enumerated()
            .compactMap { offset, item in item.addedAt.map { (added: $0, offset: offset, item: item) } }
            .filter { $0.added > 0 }
            .sorted { ($1.added, $0.offset) < ($0.added, $1.offset) }
        for entry in dated {
            let group = entry.item.kind == .live ? nil : variantsByID[entry.item.id]?.first?.id
            guard names.insert(group ?? entry.item.name.searchKey).inserted else { continue }
            newest.append(entry.item)
            if newest.count == 60 { break }
        }
        self.newest = newest
        searchable = listedOnce.map { ($0.name.searchKey, $0) }
    }

    /// Telefonda saklanan biçim. M3U adresleri içermez.
    public struct Snapshot: Codable, Sendable {
        let categories: [MediaCategory]
        let items: [MediaItem]

        /// Silinen veya gizlenen hesapların ve kategorilerin içeriği çıkarılmış hâli.
        public func filtered(sources: Set<UUID>, hiding hidden: Set<String>) -> Snapshot {
            Snapshot(
                categories: categories.filter { !hidden.contains($0.id) },
                items: items.filter { !hidden.contains($0.categoryID) && ($0.sourceID.map(sources.contains) ?? false) })
        }
    }

    /// `onlySections`, yalnızca başka listelerle birleştirilecek hesap listesi içindir: arama, tür ve yenileri içermez.
    public init(_ snapshot: Snapshot, onlySections: Bool = false) {
        self.init(categories: snapshot.categories, items: snapshot.items, onlySections: onlySections)
    }

    /// Açılışta, asıl listeler hazırlanana kadar görünen kısa liste: her kategorinin başı ve son eklenenler.
    /// `skipped` hesaplarının içeriği alınmaz.
    public func preview(perCategory limit: Int = 12, skipping skipped: Set<UUID> = []) -> Snapshot {
        let recent = Set(newest.map(\.id))
        let items = sections.flatMap { section in
            section.items.enumerated().filter { $0.offset < limit || recent.contains($0.element.id) }.map(\.element)
        }
        return Snapshot(
            categories: sections.map(\.category),
            items: items.filter { !($0.sourceID.map(skipped.contains) ?? false) })
    }

    public var snapshot: Snapshot {
        Snapshot(categories: sections.map(\.category), items: sections.flatMap(\.items))
    }

    public var isEmpty: Bool { sections.isEmpty }

    public func section(id: String) -> Section? {
        sections.first { $0.id == id }
    }

    /// Öğenin bulunduğu kategori. Kanal geçişi bu kategorinin içinde yapılır.
    public func section(containing item: MediaItem) -> Section? {
        let item = listedByID[item.id] ?? item
        return [item.categoryID, Self.uncategorizedID].lazy
            .compactMap { section(id: $0) }
            .first { $0.items.contains { $0.id == item.id } }
    }

    /// Kanalın türündeki (Spor, Haber) bütün kanallar. Kanal geçişi bunların içinde yapılır.
    public func channels(around item: MediaItem) -> [MediaItem] {
        guard let section = section(containing: item) else { return [] }
        return liveSections.first { $0.channels.contains { $0.id == item.id } }?.channels ?? section.items
    }

    /// Aynı kanalın bütün hesaplardaki ve kalitelerdeki karşılıkları. Liste hiç boş olmaz.
    public func variants(of item: MediaItem) -> [MediaItem] {
        variantsByID[item.id] ?? [itemsByID[item.id] ?? item]
    }

    /// Aynı yapım farklı kategorilerde birkaç kez geçiyorsa ilki kalır.
    public func oncePerTitle(_ items: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return items.filter { seen.insert(variantsByID[$0.id]?.first?.id ?? $0.id).inserted }
    }

    /// Verilen andan (Unix saniyesi) sonra eklenenler, yeniden eskiye. Aynı yapım bir kez sayılır.
    public func added(after date: Int) -> [MediaItem] {
        let new = searchable.lazy.map(\.item).filter { ($0.addedAt ?? 0) > date }
        return oncePerTitle(new.sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) })
    }

    /// Türün kanalları, ardından kendi adıyla listelenen kategorilerdeki aynı türden kanallar: "Exxen" içindeki "Exxen Spor 1".
    public func channels(in group: LiveGroup) -> [MediaItem] {
        let own = liveSections.filter { $0.group == .other }.flatMap(\.channels).filter { LiveGroup(channelName: $0.name) == group }
        return oncePerTitle((liveSections.first { $0.group == group }?.channels ?? []) + own)
    }

    public func item(id: String) -> MediaItem? {
        itemsByID[id]
    }

    /// Bütün kelimeleri içeren öğeler. Büyük/küçük harf ve aksan farkı gözetilmez.
    public func search(_ query: String, limit: Int = 200) -> [MediaItem] {
        let words = query.searchKey.split(separator: " ")
        guard !words.isEmpty else { return [] }
        return Array(
            searchable.lazy
                .filter { entry in words.allSatisfy { entry.key.contains($0) } }
                .map(\.item)
                .prefix(limit)
        )
    }
}

extension String {
    /// "İSTANBUL", "Istanbul" ve "ıstanbul" aynı anahtarı verir.
    public var searchKey: String {
        replacingOccurrences(of: "ı", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
