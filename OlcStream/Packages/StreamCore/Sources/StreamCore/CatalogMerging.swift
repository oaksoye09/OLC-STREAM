import Foundation

extension Catalog {
    /// Bütün hesapların içeriğini tek düzende toplar. Aynı adlı kategoriler tek kategori olur,
    /// her öğe geldiği hesabı `sourceID` ile taşır.
    /// `hidden` içindeki kategorilerin içeriği hiçbir listeye ve aramaya girmez.
    /// `allowed` verilirse yalnızca oradaki kategoriler alınır.
    public init(merging catalogs: [(sourceID: UUID, catalog: Catalog)], hiding hidden: Set<String> = [],
        only allowed: Set<String>? = nil,
        seriesGenres: SeriesGenres = SeriesGenres(), films: Set<String> = [], series: Set<String> = []
    ) {
        var categories: [MediaCategory] = []
        var known: Set<String> = [Self.uncategorizedID]
        var items: [MediaItem] = []

        for (sourceID, catalog) in catalogs {
            for section in catalog.sections {
                let id = Self.mergedID(of: section, in: sourceID)
                if hidden.contains(id) { continue }
                if let allowed, !allowed.contains(id) { continue }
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
            self.init(
                categories: categories, items: items, rows: items.rows(from: groups), variants: groups, seriesGenres: seriesGenres)
            return
        }
        let countries = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name.countryPrefix) })
        let ownFilms = items.ownFilmChannels(in: categories, films: films)
        func account(_ item: MediaItem) -> String {
            ownFilms.contains(item.id) ? item.sourceID?.uuidString ?? "" : ""
        }
        self.init(
            categories: categories, items: items,
            rows: items.sameChannels { [$0.categoryID, account($0)] },
            variants: items.sameChannels { [countries[$0.categoryID] ?? "", account($0)] }, films: films, series: series)
    }

    /// Hesaplardaki film ve dizilerin adları. Bütün gün tek film oynatan kanallar bunlarla tanınır.
    public static func filmNames(in catalogs: [Catalog]) -> Set<String> {
        var raw = Set<String>()
        for catalog in catalogs { for section in catalog.sections { for item in section.items { raw.insert(item.name) } } }
        return Set(raw.lazy.map { ProviderTitle($0).name.titleKey }.filter { $0.count >= String.shortestFilmKey })
    }

    /// Bütün hesapların kategorileri, birleşmiş kimlikleriyle. Gizlenenler de içindedir.
    public static func categories(merging catalogs: [(sourceID: UUID, catalog: Catalog)]) -> [MediaCategory] {
        var known = Set<String>()
        return catalogs.flatMap { sourceID, catalog in
            catalog.sections.map { MediaCategory(id: mergedID(of: $0, in: sourceID), name: $0.category.name) }
        }
        .filter { known.insert($0.id).inserted }
    }

    private static func mergedID(of section: Section, in sourceID: UUID) -> String {
        section.id == uncategorizedID
            ? uncategorizedID : section.category.name.categoryKey ?? "\(sourceID)/\(section.id)"
    }
}

extension [MediaItem] {
    /// Ada göre alfabetik sıra. "TRT 2", "TRT 11"den önce gelir. Ülke öneki sırayı etkilemez.
    var sortedByChannelName: [MediaItem] {
        let turkish = Locale(identifier: "tr_TR")
        // "TABII" ile "Tabii" yan yana durur: hesaplar büyük İ yerine I yazar.
        func key(_ name: String) -> String {
            name.channelWords.joined(separator: " ").replacing("I", with: "i").replacing("İ", with: "i").replacing("ı", with: "i")
        }
        return map { (name: key($0.name), item: $0) }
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
    /// Film adı taşıyanlar da böyledir: "John Wick" bir hesapta ilk filmi, ötekinde üçüncüyü oynatır.
    fileprivate func ownFilmChannels(in categories: [MediaCategory], films: Set<String>) -> Set<String> {
        let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let actorCategories = Set(names.filter { ActorPhotos.isActorCategory($0.value) }.keys)
        let allDayCategories = Set(names.filter { OwnFilmChannel.isAllDay($0.value) }.keys)
        let filmCategories = Set(names.filter { LiveGroup.candidates(categoryName: $0.value) == [.movies] }.keys)
        // Bir hesabın "Oyuncular"da verdiği kanalı başka hesap "Sinema"da verebilir.
        let actors = Set(lazy.filter { actorCategories.contains($0.categoryID) }.compactMap(\.name.channelKey))
        return Set(
            lazy.filter { item in
                actorCategories.contains(item.categoryID) || allDayCategories.contains(item.categoryID)
                    || OwnFilmChannel.isAllDay(item.name) || LiveGroup.isActorChannel(item.name)
                    || (LiveGroup.isMadeByProvider(item.name)
                        && (filmCategories.contains(item.categoryID) || item.name.filmKeys.contains(where: films.contains)))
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

extension [MediaItem] {
    /// Kanalları karıştırır. Aynı `seed` hep aynı sırayı verir. "Adile Naşit 1, 2, 3" gibi aynı adı taşıyanlar yan yana kalır.
    public func mixedByName(seed: UInt64) -> [MediaItem] {
        var groups: [String: [MediaItem]] = [:]
        var names: [String] = []
        for item in self {
            var words = item.name.channelWords.filter { $0 != "7" && $0 != "24" }
            while words.count > 1, let last = words.last, Int(last) != nil { words.removeLast() }
            let name = words.isEmpty ? item.name : words.joined().searchKey
            if groups[name] == nil { names.append(name) }
            groups[name, default: []].append(item)
        }
        var generator = SeededGenerator(state: seed)
        names.shuffle(using: &generator)
        return names.flatMap { groups[$0] ?? [] }
    }
}

/// SplitMix64.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

extension String {
    private static let qualityWords: Set<String> = [
        "sd", "hd", "fhd", "qhd", "uhd", "2k", "4k", "8k", "hevc", "h264", "h265", "2160p", "1440p", "1080p", "720p", "576p", "480p",
        "2160", "1440", "1080", "720", "576", "480", "1080i", "720i", "576i", "480i", "fullhd", "ultrahd", "hdr", "hdr10", "x264", "x265",
        "fps", "25fps", "30fps", "50fps", "60fps", "raw", "yedek", "backup", "cihaz", "alternatif",
    ]

    /// Kaliteyi yanındaki sözle birlikte anlatan söz.
    private static func isQuality(_ word: String, after previous: String, before next: String) -> Bool {
        switch word {
        case "p", "i": ["2160", "1440", "1080", "720", "576", "480"].contains(previous)
        case "full", "ultra": ["hd", "uhd"].contains(next)
        case "h", "x": ["264", "265"].contains(next)
        case "264", "265": ["h", "x"].contains(previous)
        default: false
        }
    }

    /// Ülke öneki ve görüntü kalitesi çıkarılmış ad.
    fileprivate var channelWords: [String] {
        let words = plainLetters.split { !($0.isLetter || $0.isNumber || $0 == "+" || $0 == "&") }.map(String.init)
        var name: [String] = []
        let keys = words.map(\.searchKey)
        for (index, word) in words.enumerated() {
            let key = keys[index]
            // "1080 p", "Full HD" ve "H.265" ayrı yazılınca da görüntü kalitesidir, kanalın adı değildir.
            if Self.isQuality(key, after: index > 0 ? keys[index - 1] : "", before: index + 1 < keys.count ? keys[index + 1] : "") { continue }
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
    var channelKey: String? {
        let words = channelWords
        guard !words.isEmpty else { return nil }
        var key = words.joined().searchKey
        // "beIN Sport 1" ile "beIN Sports 1" aynı kanaldır.
        if key.hasPrefix("beinsport"), !key.hasPrefix("beinsports") { key = "beinsports" + key.dropFirst("beinsport".count) }
        return LiveGroup.namesWithOptionalTV.contains(key) ? String(key.dropLast(2)) : key
    }

    /// Kısa adlar kanal adıyla karışır, onlara bakılmaz.
    fileprivate static let shortestFilmKey = 8

    /// Kanalın adı film adıysa olabileceği anahtarlar: "TR: Eyyvah Eyvah 2 HD" için "eyyvaheyvah2" ve "eyyvaheyvah".
    var filmKeys: [String] {
        var words = channelWords
        if let last = words.last, last.count == 4, Int(last) != nil { words.removeLast() }
        var keys: [String] = []
        if words.count > 1 { keys.append(words.joined().titleKey) }
        if words.count > 2, let last = words.last, Int(last) != nil { keys.append(words.dropLast().joined().titleKey) }
        return keys.filter { $0.count >= Self.shortestFilmKey }
    }

    /// Kategori adındaki, kategoriyi ayırmayan sözler.
    private static let categoryFillers: Set<String> = ["tr", "kanal", "kanallar", "kanallari", "channel", "channels", "paket", "paketi"]

    /// Hesapların aynı kategorisini birleştiren ad: "TR: TABII 4K", "Tabii Kanalları" ve "TABII" için "tabii".
    var sharedCategoryKey: String? {
        let words = plainLetters.searchKey.split { !($0.isLetter || $0.isNumber || $0 == "+" || $0 == "&") }.map(String.init)
        let telling = words.filter { !Self.categoryFillers.contains($0) }
        let name = telling.filter { !Self.qualityWords.contains($0) }
        let key = (name.isEmpty ? telling : name).joined()
        return key.isEmpty ? categoryKey : key
    }

    /// Kategorinin ekranda görünen adı, başındaki "TR:" ve süsler olmadan.
    var sharedCategoryName: String {
        func trimmed(_ text: Substring) -> Substring {
            var text = text.drop { !($0.isLetter || $0.isNumber) }
            while let last = text.last, !(last.isLetter || last.isNumber || "+)!".contains(last)) { text.removeLast() }
            return text
        }
        var name = trimmed(self[...])
        if name.prefix(2).lowercased() == "tr", let next = name.dropFirst(2).first, !(next.isLetter || next.isNumber) {
            let rest = trimmed(name.dropFirst(2))
            if !rest.isEmpty { name = rest }
        }
        return name.isEmpty ? self : String(name)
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

extension MediaCategory {
    private static let otherCodes: Set<String> = ["UK", "EN", "EX", "AR", "EXYU", "USA", "LATAM"]
    private static let countryNames: Set<String> = [
        "almanya", "almanca", "deutschland", "germany", "german", "avusturya", "austria", "fransa", "france", "french",
        "ingiltere", "england", "english", "amerika", "america", "arap", "arapca", "arabic", "arabia", "rusya", "russia",
        "russian", "hollanda", "netherlands", "nederland", "belcika", "belgium", "italya", "italy", "italia", "ispanya",
        "spain", "espana", "portekiz", "portugal", "brezilya", "brazil", "brasil", "yunanistan", "greece", "bulgaristan",
        "bulgaria", "romanya", "romania", "arnavutluk", "albania", "polonya", "poland", "polska", "iran", "irak", "iraq",
        "hindistan", "india", "indian", "pakistan", "isvicre", "switzerland", "isvec", "sweden", "norvec", "norway",
        "danimarka", "denmark", "finlandiya", "finland", "ukrayna", "ukraine", "sirbistan", "serbia", "hirvatistan", "croatia",
    ]

    private static let adultWords: Set<String> = [
        "xxx", "adult", "adults", "yetiskin", "yetiskinler", "porn", "porno", "erotik", "erotic", "18+", "+18",
    ]
    private static let childWords: Set<String> = [
        "cocuk", "cocuklar", "kids", "kid", "children", "bebek", "baby", "cizgi", "animasyon", "animation", "masal", "minik",
    ]

    private var nameWords: Set<String> {
        Set(name.searchKey.split { !($0.isLetter || $0.isNumber || $0 == "+") }.map(String.init))
    }

    /// Adında yetişkinler için olduğu yazan kategori: "XXX | Adults", "Yetişkin +18".
    public var isAdult: Bool { !nameWords.isDisjoint(with: Self.adultWords) }

    /// Adında çocuklar için olduğu yazan kategori: "TR | Çocuk", "Çizgi Film".
    public var isForChildren: Bool { !isAdult && !nameWords.isDisjoint(with: Self.childWords) }

    /// Şehir ve manzara kameraları: "TR | Şehir Kameraları", "City Cam". Gizli kamera şakaları, kamera arkası yayınları ve polis kameraları sayılmaz.
    public var isForCameras: Bool {
        let words = nameWords
        guard !isAdult, words.isDisjoint(with: ["gizli", "arkasi", "hidden", "polis", "police", "mobese"]) else { return false }
        if words.contains(where: { word in ["kamera", "camera", "webcam"].contains { word.hasPrefix($0) } }) { return true }
        // "Cam" tek başına başka yayınlara da verilen addır.
        return !words.isDisjoint(with: ["cam", "cams"]) && !words.isDisjoint(with: ["city", "sehir", "traffic", "trafik", "beach", "earth"])
    }

    /// Adı başka bir ülkeyle başlayan kategori: "DE | Sport", "[FR] Cinéma", "Almanya Spor".
    /// "TV Dizileri" ve "AT Yarışı" ülke kodu sayılmasın diye kodun ardından ayraç aranır.
    public var isForeign: Bool {
        let words = name.split { !($0.isLetter || $0.isNumber) }
        guard let first = words.first else { return false }
        if Self.countryNames.contains(String(first).searchKey) { return true }
        let separators: Set<Character> = ["|", ":", "-", "]", ")", "/", "•", "┃", "➤", "★"]
        let next = name[first.endIndex...].first { !$0.isWhitespace }
        guard let next, separators.contains(next), first.allSatisfy({ $0.isASCII && $0.isUppercase }) else { return false }
        let code = String(first)
        guard code != "TR", code != "TV" else { return false }
        return Self.otherCodes.contains(code) || (code.count == 2 && Locale.Region.isoRegions.contains { $0.identifier == code })
    }
}
