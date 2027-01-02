import StreamCore

/// Ana sayfanın bir satırı. Sıra ve gizlenenler Ayarlar > Ana sayfa'da seçilir.
enum HomeRow: Hashable, Identifiable {
    enum Standard: String, CaseIterable {
        case featured = "gorsel"
        case platforms = "platformSirasi"
        case continuing = "devam"
        case newestMovies = "yeniFilm"
        case newestSeries = "yeniDizi"
        case newestEpisodes = "yeniBolum"
        case favoriteChannels = "favoriKanal"
        case favoriteMovies = "favoriFilm"
        case favoriteSeries = "favoriDizi"
        case popular = "populer"
        case moviesOfToday = "gununFilmleri"
        case seriesOfToday = "gununDizileri"
        case genres = "turler"
        // Aşağıdakiler kapalı gelir, isteyen açar.
        case recentChannels = "sonKanal"
        case smartLists = "akilliListe"
        case wishes = "beklenen"
        case reminders = "hatirlatici"
        case recentRadios = "sonRadyo"
        case favoriteRadios = "favoriRadyo"
        case accounts = "hesapDurumu"

        var isOptional: Bool {
            switch self {
            case .recentChannels, .smartLists, .wishes, .reminders, .recentRadios, .favoriteRadios, .accounts: true
            default: false
            }
        }

        /// Seçilen tasarım kutusuna sığmaz, öteki tasarımlarda en altta durur.
        var isLoose: Bool {
            switch self {
            case .recentChannels: false
            case .popular, .moviesOfToday, .seriesOfToday: true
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
    static let accountLimitKey = "anaSayfaHesapSayisi"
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
        return rows + Standard.allCases.map(HomeRow.standard).filter { !rows.contains($0) }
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
        case .featured: "Ne izlemeli?"
        case .platforms: "Platformlar"
        case .continuing: "İzlemeye devam et"
        case .favoriteChannels: "Favori kanallar"
        case .favoriteMovies: "Favori filmler"
        case .favoriteSeries: "Favori diziler"
        case .newestMovies: "Yeni eklenen filmler"
        case .newestSeries: "Yeni eklenen diziler"
        case .newestEpisodes: "Yeni eklenen bölümler"
        case .genres: "Film türleri"
        case .recentChannels: "Son izlenen kanallar"
        case .popular: "Popüler"
        case .moviesOfToday: "Bugünün popüler filmleri"
        case .seriesOfToday: "Bugünün popüler dizileri"
        case .smartLists: "Akıllı listeler"
        case .wishes: "Beklediklerin"
        case .reminders: "Hatırlatıcılar"
        case .recentRadios: "Son dinlenen radyolar"
        case .favoriteRadios: "Favori radyolar"
        case .accounts: "Hesap durumu"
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
        case .popular: "flame.fill"
        case .moviesOfToday, .seriesOfToday: "list.number"
        case .smartLists: "wand.and.stars"
        case .wishes: "bell.badge.fill"
        case .reminders: "bell.fill"
        case .recentRadios: "dot.radiowaves.left.and.right"
        case .favoriteRadios: "star.circle.fill"
        case .accounts: "checkmark.seal.fill"
        }
    }

    var note: String? {
        switch self {
        case .continuing: "Yarım kalan filmler ve dizilerin sıradaki bölümü"
        case .recentChannels: "Son 10 kanal, üstündeki çarpıyla silinir"
        case .popular: "Şu an çok izlenenlerden hesabında bulunanlar"
        case .moviesOfToday, .seriesOfToday: "Hesabında olmayanlar da görünür, olan oradan açılır"
        case .smartLists: "Film ve Dizi'de kurduğun listeler"
        case .wishes: "Gelince haber verilmesini istediğin film ve diziler"
        case .reminders: "Kurduğun program hatırlatmaları"
        case .recentRadios, .favoriteRadios: "Dokununca çalmaya başlar. Hesabındaki radyolar burada görünmez."
        case .accounts: "Bitiş tarihi, kalan gün ve izleyen cihaz sayısı"
        default: nil
        }
    }
}
