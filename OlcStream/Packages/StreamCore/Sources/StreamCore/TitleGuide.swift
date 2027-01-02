import Foundation

/// Bir film veya dizinin tanıtım bilgisi.
public struct TitleInfo: Codable, Identifiable, Hashable, Sendable {
    /// IMDb kimliği ("tt0405159"), TMDB listelerinde "tmdb:70".
    public let id: String
    public let kind: MediaKind
    public let name: String
    public let year: Int?
    public let posterURL: URL?
    public let backgroundURL: URL?
    public let logoURL: URL?
    /// IMDb puanı, 10 üzerinden.
    public let rating: Double?
    public internal(set) var plot: String?
    public let genres: [Genre]
    public let cast: [String]
    public let runtime: String?
    public let tmdbID: Int?
    /// YouTube kimliği.
    public let trailerID: String?
    /// Türkçe adın yanında bilinen yabancı ad.
    public var originalName: String? = nil
    public var directors: [String]? = nil
    /// Listeyi veren kaynağın kendi puanı, 10 üzerinden. IMDb puanı yerine yazılmaz.
    public var listRating: Double? = nil

    public var page: URL? {
        id.hasPrefix("tt") ? URL(string: "https://www.imdb.com/title/\(id)/") : nil
    }
}

public struct EpisodeDate: Hashable, Sendable {
    public let season: Int
    public let number: Int
    public let name: String?
    /// "2026-12-28" biçiminde.
    public let day: String
}

/// Aranan içerik hakkında hesabın bildirdikleri.
public struct TitleHint: Hashable, Sendable {
    public let names: [String]
    public let year: Int?
    public let tmdbID: Int?

    /// `names` sağlayıcının yazdığı gibi verilir: "TR | Milyonluk Bebek (2004) 1080p".
    public init(names: [String], year: Int? = nil, tmdbID: Int? = nil) {
        let titles = names.map(ProviderTitle.init)
        self.names = titles.map(\.name).filter { !$0.isEmpty }.uniqued
        self.year = year ?? titles.lazy.compactMap(\.year).first
        self.tmdbID = tmdbID
    }
}

/// Tanıtım bilgisi ve popüler içerik listesi. Stremio'nun anahtar istemeyen açık kataloğunu kullanır.
public struct TitleGuide: Sendable {
    private static let base = "https://v3-cinemeta.strem.io"
    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    /// Bu katalogda karşılığı olmayan sıralarda `nil` döner. `page` sıfırdan başlar.
    func titles(_ content: TitleShelf.Content, _ kind: MediaKind, page: Int) async throws -> [TitleInfo]? {
        let catalog: String
        var filters: [String] = []
        switch content {
        case .popular, .today: catalog = "top"
        case .topRated: catalog = "imdbRating"
        case .new(let year):
            catalog = "year"
            filters.append("genre=\(year)")
        case .genre(let genre):
            guard let name = genre.catalogName else { return nil }
            catalog = "top"
            filters.append("genre=\(name)")
        case .turkish, .topic: return nil
        }
        if page > 0 { filters.append("skip=\(page * Self.pageSize)") }
        let path = ([catalog] + (filters.isEmpty ? [] : [filters.joined(separator: "&")])).joined(separator: "/")
        return try await list(kind, path: "\(path).json")
    }

    private static let pageSize = 50

    /// Aynı yapım olduğundan emin olunamıyorsa `nil` döner. Yanlış puan göstermektense hiç göstermemek yeğdir.
    public func find(_ hint: TitleHint, kind: MediaKind) async throws -> TitleInfo? {
        for name in hint.names {
            let results = try await list(kind, path: "top/search=\(name.percentEncoded).json")
            if let tmdbID = hint.tmdbID {
                for result in results.sorted(near: hint.year).prefix(3) {
                    if let info = try? await info(result.id, kind: kind), info.tmdbID == tmdbID { return info }
                }
            } else if let match = results.first(where: { $0.matches(name, year: hint.year) }) {
                return try await info(match.id, kind: kind)
            }
        }
        return nil
    }

    /// Ad, oyuncu ve yönetmene göre arama.
    public func search(_ text: String, kind: MediaKind) async throws -> [TitleInfo] {
        try await list(kind, path: "top/search=\(text.percentEncoded).json")
    }

    /// Dizinin yayın tarihi bilinen bölümleri.
    public func episodeDates(of id: String) async throws -> [EpisodeDate] {
        struct Video: Decodable {
            let season: Int?
            let episode: Int?
            let number: Int?
            let name: String?
            let title: String?
            let released: String?
        }
        struct Meta: Decodable { let videos: LossyList<Video>? }
        struct Answer: Decodable { let meta: Meta }
        let data = try await http.data(from: address(.series, "meta", "\(id.percentEncoded).json"))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw SourceError.unexpectedResponse
        }
        return (answer.meta.videos?.elements ?? []).compactMap { video in
            guard let season = video.season, season > 0, let number = video.episode ?? video.number,
                // Saat dilimi günü kaydırmasın diye yalnızca tarih okunur.
                let day = video.released.map({ String($0.prefix(10)) }), day.count == 10
            else { return nil }
            return EpisodeDate(season: season, number: number, name: video.name ?? video.title, day: day)
        }
    }

    public func info(_ id: String, kind: MediaKind) async throws -> TitleInfo {
        struct Answer: Decodable { let meta: Record }
        let data = try await http.data(from: address(kind, "meta", "\(id.percentEncoded).json"))
        guard let info = try? JSONDecoder().decode(Answer.self, from: data).meta.info(kind) else {
            throw SourceError.unexpectedResponse
        }
        return info
    }

    private func list(_ kind: MediaKind, path: String) async throws -> [TitleInfo] {
        struct Answer: Decodable { let metas: LossyList<Record> }
        let data = try await http.data(from: address(kind, "catalog", path))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw SourceError.unexpectedResponse
        }
        return answer.metas.elements.map { $0.info(kind) }
    }

    private func address(_ kind: MediaKind, _ resource: String, _ path: String) throws -> URL {
        let type = kind == .series ? "series" : "movie"
        guard let url = URL(webAddress: "\(Self.base)/\(resource)/\(type)/\(path)") else {
            throw SourceError.invalidAddress
        }
        return url
    }
}

extension TitleInfo {
    /// Türkçe adla aramada yabancı ad döndüğü için adı tutmayan sonuç ancak yılı tutuyorsa kabul edilir.
    fileprivate func matches(_ query: String, year: Int?) -> Bool {
        let sameName = name.titleKey == query.titleKey
        guard let year, let own = self.year else { return sameName }
        // Ülkelerin vizyon tarihleri bir yıl oynayabilir.
        return abs(own - year) <= (sameName ? 1 : 0)
    }
}

extension Catalog {
    /// Kullanıcının hesaplarında bu yapımın karşılıkları.
    public func items(matching title: TitleInfo) -> [MediaItem] {
        var seen = Set<String>()
        return [title.name, title.originalName].compactMap { $0 }.flatMap { name in
            search(name).filter { item in
                let own = ProviderTitle(item.name)
                guard own.name.titleKey == name.titleKey else { return false }
                guard let year = own.year, let expected = title.year else { return true }
                return abs(year - expected) <= 1
            }
            // Listede tek satırda birleşen diğer hesaplar.
            .flatMap { variants(of: $0) }
            .filter { seen.insert($0.id).inserted }
        }
    }
}

extension [TitleInfo] {
    fileprivate func sorted(near year: Int?) -> [TitleInfo] {
        guard let year else { return self }
        let near = { (info: TitleInfo) in info.year.map { abs($0 - year) <= 1 } ?? false }
        return filter(near) + filter { !near($0) }
    }
}

extension String {
    /// Noktalama, büyük harf ve aksan farkını yok sayan ad.
    public var titleKey: String {
        searchKey.filter { $0.isLetter || $0.isNumber }
    }
}

/// Sağlayıcının yazdığı addan ayıklanmış ad ve yıl.
struct ProviderTitle: Equatable {
    let name: String
    let year: Int?

    private static let noise: Set<String> = [
        "4k", "uhd", "fhd", "hd", "sd", "2160p", "1080p", "720p", "480p", "hevc", "x264", "x265", "h264", "h265", "hdr", "hdr10",
        "bluray", "brrip", "bdrip", "webrip", "webdl", "dublaj", "dublajli", "dual", "altyazi", "altyazili", "imax",
    ]

    private static let languages: Set<String> = [
        "tr", "en", "tur", "eng", "de", "ger", "fr", "fra", "ar", "ru", "es", "it", "turkce", "ingilizce", "multi", "sub", "dub",
    ]

    /// Yalnızca dil ve kalite yazan bölüm: "TR-EN", "TR Dublaj 1080p".
    private static func isTag(_ text: Substring) -> Bool {
        text.split { !($0.isLetter || $0.isNumber) }.allSatisfy {
            let word = String($0).searchKey
            return languages.contains(word) || noise.contains(word)
        }
    }

    private static func year(_ text: Substring) -> Int? {
        let digits = text.drop(while: \.isWhitespace).prefix { !$0.isWhitespace }
        guard digits.utf8.count == 4, digits.hasPrefix("19") || digits.hasPrefix("20"), let year = Int(digits),
            text[digits.endIndex...].allSatisfy(\.isWhitespace)
        else { return nil }
        return year
    }

    init(_ raw: String) {
        var text = raw
        // "TR | Ad", "NF: Ad", "[TR] Ad". Uzun bölümler adın parçasıdır ("Dune: Part Two").
        while let mark = text.firstIndex(where: { "|:]".contains($0) }) {
            let label = text[..<mark].trimmingCharacters(in: CharacterSet(charactersIn: " ["))
            let isLabel = label.count <= 3 && label.allSatisfy { $0.isUppercase || $0.isNumber } || label.allSatisfy(\.isWhitespace)
            guard isLabel || Self.noise.contains(label.searchKey) else { break }
            // "CSI: Miami", "FBI: Most Wanted"
            if text[mark] == ":", label == "CSI" || label == "FBI" { break }
            // "IT | 2017 | TR-EN": ardından yıl geliyorsa kısa söz adın kendisidir.
            if text[mark] == "|", !label.isEmpty, Self.year(text[text.index(after: mark)...].prefix { $0 != "|" }) != nil { break }
            text = String(text[text.index(after: mark)...])
        }
        // Yıl ayraç içinde veya en sonda yazar. "2012" ve "Blade Runner 2049" adın kendisidir.
        // On binlerce ad ayıklandığı için düzenli ifade kullanılmaz.
        var year: Int?
        if text.contains("|") {
            // "Molly | 1999 | TR-EN"
            var kept: [Substring] = []
            for part in text.split(separator: "|") {
                if !kept.isEmpty, let found = Self.year(part) {
                    year = found
                } else if kept.isEmpty || !Self.isTag(part) {
                    kept.append(part)
                }
            }
            text = kept.joined(separator: "|")
        }
        var plain = ""
        var rest = text[...]
        while let open = rest.firstIndex(where: { $0 == "(" || $0 == "[" }),
            let close = rest[open...].firstIndex(where: { $0 == ")" || $0 == "]" })
        {
            year = Self.year(rest[rest.index(after: open)..<close]) ?? year
            plain += rest[..<open] + " "
            rest = rest[rest.index(after: close)...]
        }
        plain += rest
        if year == nil, let dash = plain.lastIndex(where: { $0 == "-" || $0 == "–" }), dash > plain.startIndex,
            plain[plain.index(before: dash)].isWhitespace, let last = Self.year(plain[plain.index(after: dash)...])
        {
            year = last
            plain = String(plain[..<dash])
        }
        text = plain
        var words = text.split(separator: " ")
        while let last = words.last,
            words.count > 1, Self.noise.contains(String(last).searchKey) || !last.contains(where: { $0.isLetter || $0.isNumber })
        {
            words.removeLast()
        }
        name = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -–|:"))
        self.year = year
    }
}

private struct Record: Decodable {
    private struct Trailer: Decodable { let source: String }

    let id: String
    let name: String
    let year: Int?
    let poster: URL?
    let background: URL?
    let logo: URL?
    let rating: Double?
    let plot: String?
    let genres: [String]
    let cast: [String]
    let directors: [String]
    let runtime: String?
    let tmdbID: Int?
    let trailerID: String?

    private enum CodingKeys: String, CodingKey {
        case id, name, releaseInfo, year, poster, background, logo, imdbRating, description, genre, genres, cast, director
        case runtime, trailers
        case tmdbID = "moviedb_id"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        // Dizilerde "2006–2013" yazar, ilk yıl alınır.
        year = (values.text(.releaseInfo) ?? values.text(.year)).flatMap { Int($0.prefix(4)) }
        poster = values.webURL(.poster)
        background = values.webURL(.background)
        logo = values.webURL(.logo)
        rating = values.text(.imdbRating).flatMap(Double.init)
        plot = values.text(.description)
        let genres = values.list(.genres, of: String.self)
        self.genres = genres.isEmpty ? values.list(.genre, of: String.self) : genres
        cast = values.list(.cast, of: String.self)
        directors = values.list(.director, of: String.self)
        runtime = values.text(.runtime)
        tmdbID = values.integer(.tmdbID)
        trailerID = values.list(.trailers, of: Trailer.self).first?.source
    }

    func info(_ kind: MediaKind) -> TitleInfo {
        TitleInfo(
            id: id, kind: kind, name: name, year: year, posterURL: poster, backgroundURL: background, logoURL: logo,
            rating: rating, plot: plot, genres: Genre.all(in: genres.joined(separator: ", ")), cast: cast,
            runtime: runtime, tmdbID: tmdbID, trailerID: trailerID,
            directors: directors.isEmpty ? nil : directors)
    }
}

extension Genre {
    /// Kataloğun kullandığı İngilizce ad.
    fileprivate var catalogName: String? {
        switch self {
        case .horror: "Horror"
        case .thriller: "Thriller"
        case .action: "Action"
        case .comedy: "Comedy"
        case .drama: "Drama"
        case .romance: "Romance"
        case .family: "Family"
        case .animation: "Animation"
        case .adventure: "Adventure"
        case .scienceFiction: "Sci-Fi"
        case .fantasy: "Fantasy"
        case .crime: "Crime"
        case .mystery: "Mystery"
        case .war: "War"
        case .western: "Western"
        case .history: "History"
        case .documentary: "Documentary"
        case .music: nil
        }
    }
}
