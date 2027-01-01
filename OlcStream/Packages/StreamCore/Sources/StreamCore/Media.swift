import Foundation

public enum MediaKind: String, Codable, CaseIterable, Sendable {
    case live
    case movie
    case series
}

/// Listede görünen tek bir kanal, film veya dizi.
///
/// Hesaplarda yüz binlerce içerik olabilir ve aynı öğe birçok listede (kategori, tür, platform, arama) durur.
/// Her listede bütün alanları yinelenmesin diye bilgiler tek yerde tutulur, listeler ona işaret eder.
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    private let storage: Storage

    private final class Storage: Sendable {
        let id: String
        let sourceID: UUID?
        let kind: MediaKind
        let name: String
        /// Adresler metin olarak durur, `URL` nesnesi bellekte çok daha fazla yer tutar.
        let artwork: String?
        let categoryID: String
        let remoteID: Int?
        let fileExtension: String?
        let genres: [Genre]
        let addonID: String?
        let addedAt: Int?
        let direct: String?
        let rating: Double?

        init(
            id: String, sourceID: UUID?, kind: MediaKind, name: String, artwork: String?, categoryID: String, remoteID: Int?,
            fileExtension: String?, genres: [Genre], addonID: String?, addedAt: Int?, direct: String?,
            rating: Double?
        ) {
            self.id = id
            self.sourceID = sourceID
            self.kind = kind
            self.name = name
            self.artwork = artwork
            self.categoryID = categoryID
            self.remoteID = remoteID
            self.fileExtension = fileExtension
            self.genres = genres
            self.addonID = addonID
            self.addedAt = addedAt
            self.direct = direct
            self.rating = rating
        }
    }

    public var id: String { storage.id }
    /// Öğenin geldiği hesap. Hesaplar birleştirilirken doldurulur.
    public var sourceID: UUID? { storage.sourceID }
    public var kind: MediaKind { storage.kind }
    public var name: String { storage.name }
    public var artworkURL: URL? { storage.artwork.flatMap(URL.init(string:)) }
    public var categoryID: String { storage.categoryID }
    /// Xtream sunucusundaki numara. M3U listelerinden gelen öğelerde boştur.
    public var remoteID: Int? { storage.remoteID }
    public var fileExtension: String? { storage.fileExtension }
    /// Hesabın listede verdiği türler. Çoğu hesap yalnızca dizilerde verir.
    public var genres: [Genre] { storage.genres }
    /// Eklentinin verdiği kimlik. Diğer hesap türlerinde boştur.
    public var addonID: String? { storage.addonID }
    /// Sunucuya eklendiği an (Unix saniyesi). Her hesap vermez.
    public var addedAt: Int? { storage.addedAt }
    /// Hesabın listede bildirdiği puan, 10 üzerinden. Her hesap vermez.
    public var rating: Double? { storage.rating }
    /// M3U listesindeki adres. İçinde kullanıcı adı ve parola olabildiği için diske yazılmaz.
    public var directURL: URL? { storage.direct.flatMap(URL.init(string:)) }

    private enum CodingKeys: String, CodingKey {
        case id, sourceID, kind, name, artworkURL, categoryID, remoteID, fileExtension, genres, addonID, addedAt, rating
    }

    public init(
        id: String,
        sourceID: UUID? = nil,
        kind: MediaKind,
        name: String,
        artworkURL: URL? = nil,
        categoryID: String,
        remoteID: Int? = nil,
        fileExtension: String? = nil,
        genres: [Genre] = [],
        addonID: String? = nil,
        addedAt: Int? = nil,
        directURL: URL? = nil,
        rating: Double? = nil
    ) {
        storage = Storage(
            id: id, sourceID: sourceID, kind: kind, name: name, artwork: artworkURL?.absoluteString, categoryID: categoryID,
            remoteID: remoteID, fileExtension: fileExtension, genres: genres, addonID: addonID, addedAt: addedAt,
            direct: directURL?.absoluteString, rating: rating)
    }

    /// Öğeyi birleşik listeye taşır. Adresler yeniden çözümlenmez.
    func moved(to sourceID: UUID, categoryID: String) -> MediaItem {
        MediaItem(
            Storage(
                id: "\(sourceID)/\(id)", sourceID: sourceID, kind: kind, name: name, artwork: storage.artwork, categoryID: categoryID,
                remoteID: remoteID, fileExtension: fileExtension, genres: genres, addonID: addonID, addedAt: addedAt,
                direct: storage.direct, rating: rating))
    }

    private init(_ storage: Storage) { self.storage = storage }

    public static func == (first: MediaItem, second: MediaItem) -> Bool {
        let (a, b) = (first.storage, second.storage)
        return a === b
            || (a.id == b.id && a.sourceID == b.sourceID && a.kind == b.kind && a.name == b.name && a.artwork == b.artwork
                && a.categoryID == b.categoryID && a.remoteID == b.remoteID && a.fileExtension == b.fileExtension
                && a.genres == b.genres && a.addonID == b.addonID && a.addedAt == b.addedAt && a.direct == b.direct
                && a.rating == b.rating)
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encodeIfPresent(sourceID, forKey: .sourceID)
        try values.encode(kind, forKey: .kind)
        try values.encode(name, forKey: .name)
        try values.encodeIfPresent(storage.artwork, forKey: .artworkURL)
        try values.encode(categoryID, forKey: .categoryID)
        try values.encodeIfPresent(remoteID, forKey: .remoteID)
        try values.encodeIfPresent(fileExtension, forKey: .fileExtension)
        try values.encode(genres, forKey: .genres)
        try values.encodeIfPresent(addonID, forKey: .addonID)
        try values.encodeIfPresent(addedAt, forKey: .addedAt)
        try values.encodeIfPresent(rating, forKey: .rating)
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try values.decode(String.self, forKey: .id),
            sourceID: try values.decodeIfPresent(UUID.self, forKey: .sourceID),
            kind: try values.decode(MediaKind.self, forKey: .kind),
            name: try values.decode(String.self, forKey: .name),
            artworkURL: try values.decodeIfPresent(URL.self, forKey: .artworkURL),
            categoryID: try values.decode(String.self, forKey: .categoryID),
            remoteID: try values.decodeIfPresent(Int.self, forKey: .remoteID),
            fileExtension: try values.decodeIfPresent(String.self, forKey: .fileExtension),
            genres: try values.decodeIfPresent([Genre].self, forKey: .genres) ?? [],
            addonID: try values.decodeIfPresent(String.self, forKey: .addonID),
            addedAt: try values.decodeIfPresent(Int.self, forKey: .addedAt),
            rating: try values.decodeIfPresent(Double.self, forKey: .rating)
        )
    }
}

public struct MediaCategory: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct Season: Identifiable, Hashable, Sendable {
    public var id: Int { number }
    public let number: Int
    public let episodes: [Episode]
}

public struct Episode: Identifiable, Hashable, Sendable {
    public let id: Int
    public let number: Int
    public let title: String
    public let fileExtension: String
    public let duration: String?
    /// Eklentinin bölüme verdiği kimlik.
    public var addonID: String? = nil
    public var season = 1
    public var plot: String? = nil

    public var mark: WatchProgress.EpisodeMark { .init(season: season, number: number) }
}

public struct SeriesDetails: Hashable, Sendable {
    public let plot: String?
    public let genre: String?
    public let seasons: [Season]
    /// Hesabın bildirdiği özgün ad ve TMDB numarası, tanıtım bilgisini bulmaya yarar.
    public var originalName: String? = nil
    public var tmdbID: Int? = nil
    public var cast: String? = nil
    public var director: String? = nil

    /// Verilen bölümden sonra gelenler, sezon sezon.
    public func episodes(after episode: Episode) -> [Episode] {
        let all = seasons.flatMap(\.episodes)
        guard let index = all.firstIndex(where: { $0.mark == episode.mark && $0.id == episode.id }) else { return [] }
        return Array(all[(index + 1)...])
    }

    /// Verilen bölümden önce gelenler, sırasıyla.
    public func episodes(before episode: Episode) -> [Episode] {
        let all = seasons.flatMap(\.episodes)
        guard let index = all.firstIndex(where: { $0.mark == episode.mark && $0.id == episode.id }) else { return [] }
        return Array(all[..<index])
    }
}

public struct MovieDetails: Hashable, Sendable {
    public let plot: String?
    public let genre: String?
    public let releaseDate: String?
    public let duration: String?
    public let cast: String?
    public var originalName: String? = nil
    public var tmdbID: Int? = nil
    public var director: String? = nil
}

/// Yayın akışındaki tek bir program.
public struct Programme: Hashable, Codable, Sendable {
    public let title: String
    public let start: Date
    public let end: Date

    public init(title: String, start: Date, end: Date) {
        self.title = title
        self.start = start
        self.end = end
    }
}
