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
        case genres = "turler"
    }

    case standard(Standard)
    /// Kullanıcının ana sayfaya koyduğu hesap kategorisi.
    case category(MediaKind, String)

    static let storageKey = "anaSayfaSatirlari"
    static let hiddenKey = "anaSayfaGizli"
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
        }
    }
}
