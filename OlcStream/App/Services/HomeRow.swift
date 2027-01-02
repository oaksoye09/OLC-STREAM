import StreamCore

/// Ana sayfanın bir satırı. Sıra ve gizlenenler Ayarlar > Ana sayfa'da seçilir.
enum HomeRow: Hashable, Identifiable {
    enum Standard: String, CaseIterable {
        // Ayarlardaki ilk sıra da budur.
        case featured = "gorsel"
        case wishes = "beklenen"
        case platforms = "platformSirasi"
        case continuing = "devam"
        case recentChannels = "sonKanal"
        case nextEpisodes = "siradakiBolum"
        case recentMovies = "sonFilm"
        case recentSeries = "sonDizi"
        case smartLists = "akilliListe"
        case recentRadios = "sonRadyo"
        case favoriteRadios = "favoriRadyo"
        case reminders = "hatirlatici"
        case favoriteTeams = "favoriTakim"
        case liveToday = "bugunCanlida"
        case accounts = "hesapDurumu"
        case accountDetails = "hesapBuyuk"
        case newestMovies = "yeniFilm"
        case newestSeries = "yeniDizi"
        case newestEpisodes = "yeniBolum"
        case popular = "populer"
        case favoriteChannels = "favoriKanal"
        case favoriteMovies = "favoriFilm"
        case favoriteSeries = "favoriDizi"
        case moviesOfToday = "gununFilmleri"
        case seriesOfToday = "gununDizileri"
        case popularMatches = "gununMaclari"
        case genres = "turler"

        /// Kapalı gelir, isteyen açar.
        var isOptional: Bool {
            switch self {
            case .recentChannels, .nextEpisodes, .recentMovies, .recentSeries, .smartLists, .wishes, .reminders, .recentRadios, .favoriteRadios, .accounts, .accountDetails,
                 .favoriteTeams, .liveToday, .popularMatches: true
            default: false
            }
        }

        /// Seçilen tasarım kutusuna sığmaz, öteki tasarımlarda en altta durur.
        var isLoose: Bool {
            switch self {
            case .recentChannels, .nextEpisodes, .recentMovies, .recentSeries, .accounts: false
            default: isOptional
            }
        }
    }

    case standard(Standard)
    /// Kullanıcının ana sayfaya koyduğu hesap kategorisi.
    case category(MediaKind, String)

    static let storageKey = "anaSayfaSatirlari"
    static let hiddenKey = "anaSayfaGizli"
    /// Kapalı gelen satırlardan açılanlar.
    static let openedKey = "anaSayfaAcilan"
    static let simpleKey = "anaSayfaSade"
    static let simpleFavoritesKey = "anaSayfaSadeFavori"
    /// Ana sayfanın üstünde hesap düğmeleri.
    static let capsulesKey = "anaSayfaHesapKapsulleri"
    static let accountLimitKey = "anaSayfaHesapSayisi"
    static let detailLimitKey = "anaSayfaHesapBuyukSayisi"
    /// Sade ana sayfada görünenler.
    static func simpleRows(hasFavorites: Bool) -> [HomeRow] {
        let rows: [Standard] = [.recentChannels, .continuing]
        let favorites: [Standard] = [.favoriteChannels, .favoriteMovies, .favoriteSeries]
        return (hasFavorites ? rows + favorites : rows).map { .standard($0) }
    }
    private static let categoryPrefix = "kategori"

    /// Kayıtta kullanılan ad.
    var id: String {
        switch self {
        case .standard(let row): row.rawValue
        case .category(let kind, let category): "\(Self.categoryPrefix)|\(kind.rawValue)|\(category)"
        }
    }

    init?(id: String) {
        if let row = Standard(rawValue: id) {
            self = .standard(row)
            return
        }
        let parts = id.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == Self.categoryPrefix, let kind = MediaKind(rawValue: parts[1]) else { return nil }
        self = .category(kind, parts[2])
    }

    /// Kayıtlı sıra. Sonraki sürümlerde gelen yeni satırlar sona eklenir.
    static func rows(from saved: String) -> [HomeRow] {
        var rows: [HomeRow] = []
        for row in list(saved).compactMap(HomeRow.init(id:)) where !rows.contains(row) { rows.append(row) }
        // Platformlar sonradan geldi, sırasını daha önce değiştirmiş olan da üstte bulsun.
        if !rows.isEmpty, !rows.contains(.standard(.platforms)) {
            let featured = rows.firstIndex(of: .standard(.featured))
            rows.insert(.standard(.platforms), at: featured.map { $0 + 1 } ?? 0)
        }
        return filmsFirst(rows + Standard.allCases.map { HomeRow.standard($0) }.filter { !rows.contains($0) })
    }

    /// Birlikte taşınan satırlarda filmler her zaman dizilerin üstündedir, eski kayıtta tersi olsa da.
    private static func filmsFirst(_ rows: [HomeRow]) -> [HomeRow] {
        var rows = rows
        let pairs: [(Standard, Standard)] = [(.newestMovies, .newestSeries), (.favoriteMovies, .favoriteSeries), (.moviesOfToday, .seriesOfToday)]
        for (film, series) in pairs {
            if let first = rows.firstIndex(of: .standard(series)), let second = rows.firstIndex(of: .standard(film)), first < second {
                rows.swapAt(first, second)
            }
        }
        return rows
    }

    func isShown(hidden: Set<String>, opened: Set<String>) -> Bool {
        if case .standard(let row) = self, row.isOptional { return opened.contains(id) }
        return !hidden.contains(id)
    }

    static func hidden(from saved: String) -> Set<String> { Set(list(saved)) }

    static func save(_ ids: some Sequence<String>) -> String { ids.joined(separator: "\n") }

    private static func list(_ saved: String) -> [String] { saved.split(separator: "\n").map(String.init) }
}

extension HomeRow.Standard {
    var title: String {
        switch self {
        case .featured: tr("Ne izlemeli?")
        case .platforms: tr("Platformlar")
        case .continuing: tr("İzlemeye devam et")
        case .favoriteChannels: tr("Favori kanallar")
        case .favoriteMovies: tr("Favori filmler")
        case .favoriteSeries: tr("Favori diziler")
        case .newestMovies: tr("Yeni eklenen filmler")
        case .newestSeries: tr("Yeni eklenen diziler")
        case .newestEpisodes: tr("Yeni eklenen bölümler")
        case .genres: tr("Film türleri")
        case .recentChannels: tr("Son izlenen kanallar")
        case .nextEpisodes: tr("Sıradaki bölüm")
        case .recentMovies: tr("Son izlenen filmler")
        case .recentSeries: tr("Son izlenen diziler")
        case .popular: tr("Kütüphanede popüler")
        case .favoriteTeams: tr("Favori takımım")
        case .liveToday: tr("Bugün canlıda")
        case .popularMatches: tr("Günün popüler maçları")
        case .moviesOfToday: tr("Trend filmler")
        case .seriesOfToday: tr("Trend diziler")
        case .smartLists: tr("Akıllı listeler")
        case .wishes: tr("Beklediklerin")
        case .reminders: tr("Hatırlatıcılarım")
        case .recentRadios: tr("Son dinlenen radyolar")
        case .favoriteRadios: tr("Favori radyolar")
        case .accounts: tr("Hesap durumu")
        case .accountDetails: tr("Hesap bilgileri (büyük)")
        }
    }

    var symbol: String {
        switch self {
        case .featured: "sparkles.tv"
        case .platforms: "square.grid.2x2.fill"
        case .continuing: "play.circle"
        case .favoriteChannels, .favoriteMovies, .favoriteSeries: "star.fill"
        case .newestMovies, .newestSeries, .newestEpisodes: "sparkles"
        case .genres: "film"
        case .recentChannels: "tv"
        case .nextEpisodes: "forward.end.fill"
        case .recentMovies: "film"
        case .recentSeries: "play.rectangle.on.rectangle"
        case .popular: "flame.fill"
        case .moviesOfToday, .seriesOfToday: "list.number"
        case .smartLists: "wand.and.stars"
        case .wishes: "bell.badge.fill"
        case .reminders: "bell.fill"
        case .recentRadios: "dot.radiowaves.left.and.right"
        case .favoriteRadios: "star.circle.fill"
        case .accounts: "checkmark.seal.fill"
        case .accountDetails: "person.text.rectangle.fill"
        case .favoriteTeams: "star.square.on.square"
        case .liveToday: "sportscourt.fill"
        case .popularMatches: "trophy.fill"
        }
    }

    var note: String? {
        switch self {
        case .continuing: tr("Yarım kalan filmler ve dizilerin sıradaki bölümü")
        case .recentChannels: tr("Son 10 kanal, üstündeki çarpıyla silinir")
        case .nextEpisodes: tr("İzlediğin dizilerin yarım kalan ya da sıradaki bölümü")
        case .popular: tr("Şu an çok izlenenlerden hesabında bulunanlar")
        case .moviesOfToday, .seriesOfToday: tr("Hesabında olmayanlar da görünür, olan oradan açılır")
        case .smartLists: tr("Film ve Dizi'de kurduğun listeler")
        case .wishes: tr("Gelince haber verilmesini istediğin film ve diziler")
        case .reminders: tr("Kurduğun program hatırlatmaları")
        case .recentRadios, .favoriteRadios: tr("Dokununca çalmaya başlar. Hesabındaki radyolar burada görünmez.")
        case .accounts, .accountDetails: tr("Bitiş tarihi, kalan gün ve izleyen cihaz sayısı")
        case .favoriteTeams: tr("Spor'da favoriye eklediğin takımların yaklaşan maçları ve son sonuçları")
        case .liveToday: tr("Bugünkü ve şu an oynanan maçlar")
        case .popularMatches: tr("Günün öne çıkan maçları büyük kartlarla, dokununca maçın ayrıntısı ve kanalları açılır")
        default: nil
        }
    }
}

/// Ayarlarda tek satır olarak görünen ana sayfa satırları.
enum HomeGroup: String, CaseIterable {
    case newest, favorites, today

    var members: [HomeRow.Standard] {
        switch self {
        case .newest: [.newestMovies, .newestSeries, .newestEpisodes]
        case .favorites: [.favoriteChannels, .favoriteMovies, .favoriteSeries]
        case .today: [.moviesOfToday, .seriesOfToday]
        }
    }

    var title: String {
        switch self {
        case .newest: tr("Kütüphanede son eklenenler")
        case .favorites: tr("Favoriler")
        case .today: tr("TMDB popüler film ve diziler")
        }
    }

    var symbol: String {
        switch self {
        case .newest: "sparkles"
        case .favorites: "star.fill"
        case .today: "globe"
        }
    }

    var note: String? {
        switch self {
        case .newest: tr("Hesabına yeni eklenen filmler, diziler ve bölümler")
        case .favorites: nil
        case .today: tr("Hesabında olmayanlar da görünür, olan oradan açılır")
        }
    }

    /// Satırın grubu, tek başınaysa nil.
    static func of(_ row: HomeRow) -> HomeGroup? {
        guard case .standard(let standard) = row else { return nil }
        return allCases.first { $0.members.contains(standard) }
    }
}

/// Ana sayfa ayarındaki bir satır: tek bir ana sayfa satırı ya da birlikte taşınan bir grup.
struct HomeChoice: Identifiable {
    let group: HomeGroup?
    var rows: [HomeRow]

    var id: String { group.map { "grup-" + $0.rawValue } ?? rows[0].id }

    /// Grubun satırları ilkinin yerinde toplanır.
    static func all(from rows: [HomeRow]) -> [HomeChoice] {
        var choices: [HomeChoice] = []
        for row in rows {
            let group = HomeGroup.of(row)
            if let group, let index = choices.firstIndex(where: { $0.group == group }) {
                choices[index].rows.append(row)
            } else {
                choices.append(HomeChoice(group: group, rows: [row]))
            }
        }
        return choices
    }
}
