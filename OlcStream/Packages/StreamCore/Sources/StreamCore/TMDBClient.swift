import Foundation

/// The Movie Database. Anahtarı kullanıcı kendi üyeliğinden alıp ayarlara ekler.
struct TMDBClient: Sendable {
    private static let base = "https://api.themoviedb.org/3"
    private let key: String
    private let http: any HTTPFetching

    init(key: String, http: any HTTPFetching) {
        self.key = key
        self.http = http
    }

    func titles(_ content: TitleShelf.Content, _ kind: MediaKind, page: Int) async throws -> [TitleInfo] {
        let type = Self.type(kind)
        var query = ["language": "tr-TR", "page": String(page + 1), "include_adult": "false"]
        var path = "discover/\(type)"
        switch content {
        case .popular: path = "\(type)/popular"
        case .today: path = "trending/\(type)/day"
        case .topRated: path = "\(type)/top_rated"
        case .new(let year):
            query[kind == .series ? "first_air_date_year" : "primary_release_year"] = String(year)
            query["sort_by"] = "popularity.desc"
        case .turkish:
            query["with_original_language"] = "tr"
            query["sort_by"] = "popularity.desc"
        case .genre(let genre):
            guard let id = genre.tmdbID(kind) else { return [] }
            query["with_genres"] = String(id)
        case .topic(let word):
            guard let id = try await keywordID(word) else { return [] }
            query["with_keywords"] = String(id)
        }
        let answer: Page<Record> = try await get(path, query)
        return answer.results.elements.map { $0.info(kind) }
    }

    /// Türkçe veya özgün adı birebir aynı olan film.
    func film(named name: String, year: Int?) async throws -> TitleInfo? {
        var query = ["language": "tr-TR", "query": name, "include_adult": "false"]
        if let year { query["year"] = String(year) }
        let answer: Page<Record> = try await get("search/movie", query)
        return answer.results.elements
            .first { [$0.title, $0.original_title].contains { $0?.titleKey == name.titleKey } }?
            .info(.movie)
    }

    /// Adı birebir aynı olan oyuncunun film ve dizileri, en bilinen başta.
    func works(of actor: String) async throws -> [TitleInfo] {
        struct Person: Decodable {
            let id: Int
            let name: String
        }
        struct Credits: Decodable { let cast: LossyList<Credit> }
        let people: Page<Person> = try await get("search/person", ["query": actor, "include_adult": "false"])
        guard let person = people.results.elements.first(where: { $0.name.titleKey == actor.titleKey }) else { return [] }
        let credits: Credits = try await get("person/\(person.id)/combined_credits", ["language": "tr-TR"])
        var seen = Set<String>()
        return credits.cast.elements
            .filter { !$0.isTalkShow }
            .sorted { ($0.vote_count ?? 0) > ($1.vote_count ?? 0) }
            .map { $0.record.info($0.media_type == "tv" ? .series : .movie) }
            // Film ve dizi numaraları ayrı sayılır, aynı numara iki yapım olabilir.
            .filter { !$0.name.isEmpty && seen.insert("\($0.kind.rawValue)-\($0.id)").inserted }
    }

    func imdbID(of id: Int, _ kind: MediaKind) async throws -> String? {
        struct Answer: Decodable { let imdb_id: String? }
        let answer: Answer = try await get("\(Self.type(kind))/\(id)/external_ids", [:])
        return answer.imdb_id.flatMap { $0.hasPrefix("tt") ? $0 : nil }
    }

    /// Filmden yazısız sahneler, en beğenilen başta.
    func scenes(of id: Int, _ kind: MediaKind) async throws -> [URL] {
        struct Answer: Decodable { let backdrops: LossyList<Picture> }
        struct Picture: Decodable { let file_path: String }
        let answer: Answer = try await get("\(Self.type(kind))/\(id)/images", ["include_image_language": "null"])
        return answer.backdrops.elements.compactMap { URL(webAddress: "https://image.tmdb.org/t/p/w780\($0.file_path)") }
    }

    func plot(of id: Int, _ kind: MediaKind) async throws -> String? {
        let answer: Record = try await get("\(Self.type(kind))/\(id)", ["language": "tr-TR"])
        return answer.info(kind).plot
    }

    /// Aynı adla başlayan başka kelimeler de döner ("zombie", "zombie apocalypse"), yalnızca birebir olan alınır.
    private func keywordID(_ word: String) async throws -> Int? {
        struct Keyword: Decodable {
            let id: Int
            let name: String
        }
        let answer: Page<Keyword> = try await get("search/keyword", ["query": word])
        return answer.results.elements.first { $0.name.lowercased() == word }?.id
    }

    private func get<Answer: Decodable>(_ path: String, _ query: [String: String]) async throws -> Answer {
        // Kısa anahtar adrese, uzun "okuma belirteci" başlığa yazılır.
        let isToken = key.count > 40
        var components = URLComponents(string: "\(Self.base)/\(path)")
        components?.queryItems = (query.merging(isToken ? [:] : ["api_key": key]) { $1 })
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components?.url else { throw SourceError.invalidAddress }
        let headers = isToken ? ["Authorization": "Bearer \(key)"] : [:]
        let data = try await http.data(for: HTTPRequest(url: url, headers: headers))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw SourceError.unexpectedResponse
        }
        return answer
    }

    private static func type(_ kind: MediaKind) -> String {
        kind == .series ? "tv" : "movie"
    }
}

private struct Page<Element: Decodable>: Decodable {
    let results: LossyList<Element>
}

private struct Record: Decodable {
    let id: Int
    let title: String?
    let original_title: String?
    let name: String?
    let original_name: String?
    let release_date: String?
    let first_air_date: String?
    let poster_path: String?
    let backdrop_path: String?
    let overview: String?
    let vote_average: Double?

    func info(_ kind: MediaKind) -> TitleInfo {
        let shown = title ?? name ?? ""
        let original = original_title ?? original_name
        return TitleInfo(
            id: "tmdb:\(id)", kind: kind, name: shown,
            year: (release_date ?? first_air_date).flatMap { Int($0.prefix(4)) },
            posterURL: image(poster_path, "w342"), backgroundURL: image(backdrop_path, "w1280"), logoURL: nil,
            // TMDB'nin kendi puanı IMDb puanı diye gösterilmesin.
            rating: nil, plot: overview.flatMap { $0.isEmpty ? nil : $0 }, genres: [], cast: [], runtime: nil,
            tmdbID: id, trailerID: nil, originalName: original?.titleKey == shown.titleKey ? nil : original,
            listRating: vote_average.flatMap { $0 > 0 ? $0 : nil })
    }

    private func image(_ path: String?, _ size: String) -> URL? {
        path.flatMap { URL(webAddress: "https://image.tmdb.org/t/p/\(size)\($0)") }
    }
}

private struct Credit: Decodable {
    let record: Record
    let media_type: String?
    let vote_count: Int?
    let genre_ids: [Int]?

    private enum CodingKeys: String, CodingKey { case media_type, vote_count, genre_ids }

    init(from decoder: any Decoder) throws {
        record = try Record(from: decoder)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        media_type = try values.decodeIfPresent(String.self, forKey: .media_type)
        vote_count = try values.decodeIfPresent(Int.self, forKey: .vote_count)
        genre_ids = try values.decodeIfPresent([Int].self, forKey: .genre_ids)
    }

    /// Haber ve sohbet programlarına konuk olması oyunculuk değildir.
    var isTalkShow: Bool { (genre_ids ?? []).contains { $0 == 10763 || $0 == 10767 } }
}

extension Genre {
    /// Dizilerin tür listesi filmlerinkinden kısadır, bazıları birleşiktir.
    func tmdbID(_ kind: MediaKind) -> Int? {
        let isSeries = kind == .series
        return switch self {
        case .horror: isSeries ? nil : 27
        case .thriller: isSeries ? nil : 53
        case .action: isSeries ? 10759 : 28
        case .comedy: 35
        case .drama: 18
        case .romance: isSeries ? nil : 10749
        case .family: 10751
        case .animation: 16
        case .adventure: isSeries ? 10759 : 12
        case .scienceFiction: isSeries ? 10765 : 878
        case .fantasy: isSeries ? 10765 : 14
        case .crime: 80
        case .mystery: 9648
        case .war: isSeries ? 10768 : 10752
        case .western: 37
        case .history: isSeries ? nil : 36
        case .documentary: 99
        case .music: isSeries ? nil : 10402
        }
    }
}
