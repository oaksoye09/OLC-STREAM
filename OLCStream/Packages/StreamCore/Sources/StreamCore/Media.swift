import Foundation

public enum MediaKind: String, Codable, CaseIterable, Sendable {
    case live
    case movie
    case series
}

/// Listede görünen tek bir kanal, film veya dizi.
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    /// Öğenin geldiği hesap. Hesaplar birleştirilirken doldurulur.
    public let sourceID: UUID?
    public let kind: MediaKind
    public let name: String
    public let artworkURL: URL?
    public let categoryID: String
    /// Xtream sunucusundaki numara. M3U listelerinden gelen öğelerde boştur.
    public let remoteID: Int?
    public let fileExtension: String?
    /// Hesabın listede verdiği türler. Çoğu hesap yalnızca dizilerde verir.
    public let genres: [Genre]
    /// Eklentinin verdiği kimlik. Diğer hesap türlerinde boştur.
    public let addonID: String?
    /// Sunucuya eklendiği an (Unix saniyesi). Her hesap vermez.
    public let addedAt: Int?
    /// M3U listesindeki adres. İçinde kullanıcı adı ve parola olabildiği için diske yazılmaz.
    public let directURL: URL?

    private enum CodingKeys: String, CodingKey {
        case id, sourceID, kind, name, artworkURL, categoryID, remoteID, fileExtension, genres, addonID, addedAt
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
        directURL: URL? = nil
    ) {
        self.id = id
        self.sourceID = sourceID
        self.kind = kind
        self.name = name
        self.artworkURL = artworkURL
        self.categoryID = categoryID
        self.remoteID = remoteID
        self.fileExtension = fileExtension
        self.genres = genres
        self.addonID = addonID
        self.addedAt = addedAt
        self.directURL = directURL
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
            addedAt: try values.decodeIfPresent(Int.self, forKey: .addedAt)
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
