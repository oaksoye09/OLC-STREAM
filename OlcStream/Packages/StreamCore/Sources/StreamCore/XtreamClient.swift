import Foundation

public struct AccountStatus: Hashable, Sendable {
    /// Boşsa sunucu bitiş tarihi bildirmemiştir.
    public let expiry: Date?
    public let maxConnections: Int?
    /// Hesabı şu an izleyen cihaz sayısı.
    public let activeConnections: Int?
}

public struct XtreamClient: Sendable {
    public let account: XtreamAccount
    private let http: any HTTPFetching

    public init(account: XtreamAccount, http: any HTTPFetching) {
        self.account = account
        self.http = http
    }

    /// Hesabın geçerli ve etkin olduğunu doğrular.
    public func authenticate() async throws -> AccountStatus {
        let response: LoginResponse = try await fetch(account.apiURL())
        guard let user = response.user, user.isAuthorized else { throw SourceError.invalidCredentials }
        if let status = user.status, status.lowercased() != "active", status.lowercased() != "trial" {
            throw SourceError.accountInactive(status: status)
        }
        return AccountStatus(
            expiry: user.expiry.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            maxConnections: user.maxConnections,
            activeConnections: user.activeConnections
        )
    }

    public func catalog(for kind: MediaKind) async throws -> Catalog {
        let (categoryAction, itemAction) =
            switch kind {
            case .live: ("get_live_categories", "get_live_streams")
            case .movie: ("get_vod_categories", "get_vod_streams")
            case .series: ("get_series_categories", "get_series")
            }
        async let categories: LossyList<CategoryRecord> = fetch(account.apiURL(action: categoryAction))
        async let items: LossyList<ItemRecord> = fetch(account.apiURL(action: itemAction))
        let known = try await categories.elements
        let ids = Set(known.map(\.id))
        return Catalog(
            categories: known.map { MediaCategory(id: $0.id, name: $0.name) },
            items: try await items.elements.map { $0.mediaItem(kind: kind, categories: ids) }
        )
    }

    public func movieDetails(id: Int) async throws -> MovieDetails {
        let response: DetailsResponse = try await fetch(
            account.apiURL(action: "get_vod_info", parameters: [("vod_id", String(id))]))
        let info = response.info
        return MovieDetails(
            plot: info?.plot, genre: info?.genre, releaseDate: info?.releaseDate,
            duration: info?.duration, cast: info?.cast, originalName: info?.originalName, tmdbID: info?.tmdbID,
            director: info?.director)
    }

    public func seriesDetails(id: Int) async throws -> SeriesDetails {
        let response: DetailsResponse = try await fetch(
            account.apiURL(action: "get_series_info", parameters: [("series_id", String(id))]))
        return SeriesDetails(
            plot: response.info?.plot, genre: response.info?.genre, seasons: response.seasons,
            originalName: response.info?.originalName, tmdbID: response.info?.tmdbID,
            cast: response.info?.cast, director: response.info?.director)
    }

    /// Şu anki ve sonraki programlar, başlangıç saatine göre sıralı.
    public func programmes(liveID: Int, limit: Int = 4) async throws -> [Programme] {
        let response: ProgrammeResponse = try await fetch(
            account.apiURL(
                action: "get_short_epg",
                parameters: [("stream_id", String(liveID)), ("limit", String(limit))]))
        return response.programmes.sorted { $0.start < $1.start }
    }

    private func fetch<Response: Decodable>(_ url: URL) async throws -> Response {
        let data = try await http.data(from: url)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw SourceError.unexpectedResponse
        }
    }
}

// MARK: - Sunucu yanıtları

private struct LoginResponse: Decodable {
    struct User: Decodable {
        let isAuthorized: Bool
        let status: String?
        let expiry: Int?
        let maxConnections: Int?
        let activeConnections: Int?

        enum CodingKeys: String, CodingKey {
            case auth, status
            case expiry = "exp_date"
            case maxConnections = "max_connections"
            case activeConnections = "active_cons"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            isAuthorized = values.integer(.auth) == 1
            status = values.text(.status)
            expiry = values.integer(.expiry)
            maxConnections = values.integer(.maxConnections)
            activeConnections = values.integer(.activeConnections)
        }
    }

    let user: User?

    enum CodingKeys: String, CodingKey {
        case user = "user_info"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Alan hiç yoksa karşıdaki bir Xtream sunucusu değildir.
        guard values.contains(.user) else { throw SourceError.unexpectedResponse }
        user = try? values.decode(User.self, forKey: .user)
    }
}

private struct CategoryRecord: Decodable {
    let id: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case id = "category_id"
        case name = "category_name"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = values.text(.id) else { throw SourceError.unexpectedResponse }
        self.id = id
        name = values.text(.name) ?? tr("Adsız kategori")
    }
}

private struct ItemRecord: Decodable {
    let id: Int
    let name: String
    let artwork: URL?
    let categoryID: String?
    /// Bazı sunucular yayının kategorisini yalnızca burada bildirir.
    let otherCategoryIDs: [String]
    let fileExtension: String?
    let genre: String?
    let addedAt: Int?
    let rating: Double?

    enum CodingKeys: String, CodingKey {
        case name, cover, genre, added, rating
        case lastModified = "last_modified"
        case streamID = "stream_id"
        case seriesID = "series_id"
        case icon = "stream_icon"
        case categoryID = "category_id"
        case categoryIDs = "category_ids"
        case fileExtension = "container_extension"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = values.integer(.streamID) ?? values.integer(.seriesID) else {
            throw SourceError.unexpectedResponse
        }
        self.id = id
        name = values.text(.name) ?? tr("Adsız yayın")
        artwork = values.webURL(.icon) ?? values.webURL(.cover)
        categoryID = values.text(.categoryID)
        otherCategoryIDs = (try? values.decode([Int].self, forKey: .categoryIDs))?.map(String.init)
            ?? (try? values.decode([String].self, forKey: .categoryIDs)) ?? []
        fileExtension = values.text(.fileExtension)
        genre = values.text(.genre)
        // Dizilerde yeni bölümün geldiği an yazar.
        addedAt = values.integer(.added) ?? values.integer(.lastModified)
        // Puanı olmayan yapımda "0" ya da boş yazar.
        rating = ((try? values.decode(Double.self, forKey: .rating)) ?? values.text(.rating).flatMap(Double.init)).flatMap { $0 > 0 && $0 <= 10 ? $0 : nil }
    }

    func mediaItem(kind: MediaKind, categories: Set<String>) -> MediaItem {
        let isKnown = categoryID.map(categories.contains) == true
        let category = isKnown ? categoryID : otherCategoryIDs.first(where: categories.contains) ?? categoryID
        return MediaItem(
            id: "\(kind.rawValue)-\(id)",
            kind: kind,
            name: name,
            artworkURL: artwork,
            categoryID: category ?? Catalog.uncategorizedID,
            remoteID: id,
            fileExtension: fileExtension,
            genres: genre.map(Genre.all(in:)) ?? [],
            addedAt: addedAt,
            rating: rating
        )
    }
}

private struct DetailsResponse: Decodable {
    struct Info: Decodable {
        let plot: String?
        let genre: String?
        let releaseDate: String?
        let duration: String?
        let cast: String?
        let director: String?
        let originalName: String?
        let tmdbID: Int?

        enum CodingKeys: String, CodingKey {
            case plot, description, genre, releasedate, releaseDate, duration, cast, director, tmdb, tmdb_id, o_name
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            plot = values.text(.plot) ?? values.text(.description)
            genre = values.text(.genre)
            releaseDate = values.text(.releasedate) ?? values.text(.releaseDate)
            duration = values.text(.duration)
            cast = values.text(.cast)
            director = values.text(.director)
            originalName = values.text(.o_name)
            // Bilinmeyen numara sıfır yazılır.
            tmdbID = (values.integer(.tmdb_id) ?? values.integer(.tmdb)).flatMap { $0 > 0 ? $0 : nil }
        }
    }

    struct EpisodeRecord: Decodable {
        struct Info: Decodable {
            let duration: String?
            let plot: String?

            enum CodingKeys: String, CodingKey { case duration, plot, overview }

            init(from decoder: any Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                duration = values.text(.duration)
                plot = values.text(.plot) ?? values.text(.overview)
            }
        }

        let season: Int?
        let id: Int
        let number: Int?
        let title: String?
        let fileExtension: String?
        let duration: String?
        let plot: String?

        enum CodingKeys: String, CodingKey {
            case id, title, season, info
            case number = "episode_num"
            case fileExtension = "container_extension"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = values.integer(.id) else { throw SourceError.unexpectedResponse }
            self.id = id
            season = values.integer(.season)
            number = values.integer(.number)
            title = values.text(.title)
            fileExtension = values.text(.fileExtension)
            let info = try? values.decode(Info.self, forKey: .info)
            duration = info?.duration
            plot = info?.plot
        }
    }

    let info: Info?
    let seasons: [Season]

    enum CodingKeys: String, CodingKey {
        case info, episodes
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        info = try? values.decode(Info.self, forKey: .info)

        // Bölümler ya {"1": [...]} biçiminde sezon numarasıyla ya da düz [[...], [...]] olarak gelir.
        var numbered: [(season: Int, episodes: [EpisodeRecord])] = []
        if let byNumber = try? values.decode([String: LossyList<EpisodeRecord>].self, forKey: .episodes) {
            numbered = byNumber.compactMap { key, list in Int(key).map { ($0, list.elements) } }
        } else if let nested = try? values.decode([LossyList<EpisodeRecord>].self, forKey: .episodes) {
            numbered = nested.enumerated().map { index, list in
                (list.elements.first?.season ?? index + 1, list.elements)
            }
        }
        seasons = numbered
            .filter { !$0.episodes.isEmpty }
            .sorted { $0.season < $1.season }
            .map { season, records in
                Season(
                    number: season,
                    episodes: records.enumerated().map { index, record in
                        let number = record.number ?? index + 1
                        return Episode(
                            id: record.id,
                            number: number,
                            title: record.title ?? tr("\(number). bölüm"),
                            fileExtension: record.fileExtension ?? "mp4",
                            duration: record.duration,
                            season: season,
                            plot: record.plot
                        )
                    }
                )
            }
    }
}

private struct ProgrammeResponse: Decodable {
    private struct Record: Decodable {
        let programme: Programme

        enum CodingKeys: String, CodingKey {
            case title
            case start = "start_timestamp"
            case stop = "stop_timestamp"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let encoded = values.text(.title), let start = values.integer(.start),
                let stop = values.integer(.stop), stop > start
            else { throw SourceError.unexpectedResponse }
            // Başlıklar base64 ile gelir, bazı sunucular düz metin gönderir.
            let title = Data(base64Encoded: encoded).flatMap { String(data: $0, encoding: .utf8) } ?? encoded
            programme = Programme(
                title: title,
                start: Date(timeIntervalSince1970: TimeInterval(start)),
                end: Date(timeIntervalSince1970: TimeInterval(stop)))
        }
    }

    let programmes: [Programme]

    enum CodingKeys: String, CodingKey {
        case listings = "epg_listings"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        programmes = values.list(.listings, of: Record.self).map(\.programme)
    }
}
