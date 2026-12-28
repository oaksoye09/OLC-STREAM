import Foundation

extension Catalog {
    /// Bütün hesapların içeriğini tek düzende toplar. Aynı adlı kategoriler tek kategori olur,
    /// her öğe geldiği hesabı `sourceID` ile taşır.
    public init(merging catalogs: [(sourceID: UUID, catalog: Catalog)]) {
        var categories: [MediaCategory] = []
        var known: Set<String> = [Self.uncategorizedID]
        var items: [MediaItem] = []

        for (sourceID, catalog) in catalogs {
            for section in catalog.sections {
                let id =
                    section.id == Self.uncategorizedID
                    ? Self.uncategorizedID
                    : section.category.name.categoryKey ?? "\(sourceID)/\(section.id)"
                if known.insert(id).inserted {
                    categories.append(MediaCategory(id: id, name: section.category.name))
                }
                items += section.items.map { item in
                    MediaItem(
                        id: "\(sourceID)/\(item.id)",
                        sourceID: sourceID,
                        kind: item.kind,
                        name: item.name,
                        artworkURL: item.artworkURL,
                        categoryID: id,
                        remoteID: item.remoteID,
                        fileExtension: item.fileExtension,
                        genres: item.genres,
                        addonID: item.addonID,
                        addedAt: item.addedAt,
                        directURL: item.directURL
                    )
                }
            }
        }
        guard items.first?.kind == .live else {
            let groups = items.sameTitles
            self.init(categories: categories, items: items, rows: items.rows(from: groups), variants: groups)
            return
        }
        let sorted = items.sortedByChannelName
        let countries = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name.countryPrefix) })
        let ownFilms = sorted.ownFilmChannels(in: categories)
        func account(_ item: MediaItem) -> String {
            ownFilms.contains(item.id) ? item.sourceID?.uuidString ?? "" : ""
        }
        self.init(
            categories: categories, items: sorted,
            rows: sorted.sameChannels { [$0.categoryID, account($0)] },
            variants: sorted.sameChannels { [countries[$0.categoryID] ?? "", account($0)] })
    }
}

extension [MediaItem] {
    /// Ada göre alfabetik sıra. "TRT 2", "TRT 11"den önce gelir. Ülke öneki sırayı etkilemez.
    fileprivate var sortedByChannelName: [MediaItem] {
        let turkish = Locale(identifier: "tr_TR")
        return map { (name: $0.name.channelWords.joined(separator: " "), item: $0) }
            .enumerated()
            .sorted { left, right in
                switch left.element.name.compare(
                    right.element.name, options: [.caseInsensitive, .numeric], range: nil, locale: turkish)
                {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: left.offset < right.offset
                }
            }
            .map(\.element.item)
    }

    /// Her hesapta başka film oynayan kanallar. Bunlar hesaplar arasında birleşmez, listede alt alta durur.
    fileprivate func ownFilmChannels(in categories: [MediaCategory]) -> Set<String> {
        let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let actorCategories = Set(names.filter { ActorPhotos.isActorCategory($0.value) }.keys)
        let allDayCategories = Set(names.filter { OwnFilmChannel.isAllDay($0.value) }.keys)
        // Bir hesabın "Oyuncular"da verdiği kanalı başka hesap "Sinema"da verebilir.
        let actors = Set(lazy.filter { actorCategories.contains($0.categoryID) }.compactMap(\.name.channelKey))
        return Set(
            lazy.filter { item in
                actorCategories.contains(item.categoryID) || allDayCategories.contains(item.categoryID)
                    || OwnFilmChannel.isAllDay(item.name)
                    || (!actors.isEmpty && item.name.channelKey.map(actors.contains) == true)
            }.map(\.id))
    }

    /// Aynı bölümde aynı adı taşıyan kanallar. Yalnızca birden fazla üyesi olan gruplar döner.
    /// Listede grubun ilk üyesi göründüğü için adında SD yazanlar sona kalır.
    fileprivate func sameChannels(in part: (MediaItem) -> [String]) -> [[MediaItem]] {
        var groups: [[String]: [MediaItem]] = [:]
        for item in self {
            guard let channel = item.name.channelKey else { continue }
            groups[part(item) + [channel], default: []].append(item)
        }
        return groups.values.filter { $0.count > 1 }.map { group in
            group.filter { $0.quality != .standard } + group.filter { $0.quality == .standard }
        }
    }
}

extension String {
    private static let qualityWords: Set<String> = [
        "sd", "hd", "fhd", "qhd", "uhd", "2k", "4k", "8k", "hevc", "h264", "h265", "2160p", "1440p", "1080p", "720p", "576p", "480p",
        "2160", "1440", "1080", "720", "576", "480", "fps", "50fps", "60fps", "raw", "yedek", "backup", "cihaz", "alternatif",
    ]

    /// Ülke öneki ve görüntü kalitesi çıkarılmış ad.
    fileprivate var channelWords: [String] {
        let words = plainLetters.split { !($0.isLetter || $0.isNumber || $0 == "+" || $0 == "&") }.map(String.init)
        var name: [String] = []
        for word in words {
            let key = word.searchKey
            // "50 FPS" içindeki sayı kanal numarası değildir.
            if key == "fps", let last = name.last, last.allSatisfy(\.isNumber) { name.removeLast() }
            if !Self.qualityWords.contains(key) { name.append(word) }
        }
        if name.count > 1, name.first?.searchKey == "tr" { name.removeFirst() }
        return name.isEmpty ? words : name
    }

    /// "DE | Sport" → "de". Türkiye ve öneksiz kategoriler boştur. Aynı adı taşıyan başka ülke kanalları karışmasın diye kullanılır.
    fileprivate var countryPrefix: String {
        let words = split { !($0.isLetter || $0.isNumber) }
        guard let first = words.first, first.count == 2, first.allSatisfy(\.isUppercase), words.count > 1 else { return "" }
        let key = String(first).searchKey
        return key == "tr" || Self.qualityWords.contains(key) ? "" : key
    }

    /// "TR: TRT 1 FHD", "TRT1 HD" ve "TRT 1" aynı anahtarı verir. "TRT 1" ile "TRT 11" ayrı kalır.
    fileprivate var channelKey: String? {
        let words = channelWords
        return words.isEmpty ? nil : words.joined().searchKey
    }

    /// "TR | SPOR", "[TR] Spor" ve "spor" aynı anahtarı verir.
    /// Diğer ülke önekleri korunur: "DE: Spor" ayrı bir kategoridir.
    var categoryKey: String? {
        var words = searchKey
            .split { !($0.isLetter || $0.isNumber || $0 == "+" || $0 == "&") }
        if words.count > 1, words.first == "tr" { words.removeFirst() }
        return words.isEmpty ? nil : words.joined()
    }
}
