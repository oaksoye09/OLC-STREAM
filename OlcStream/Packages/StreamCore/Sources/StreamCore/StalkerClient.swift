import Foundation

/// Stalker (Ministra) portalıyla konuşur. Portal, MAC adresine geçici bir anahtar verir
/// ve yayın adresini ancak içerik açılırken oluşturur.
public actor StalkerClient {
    /// Portal filmleri on dörder verir. Her kategoriden en yeni bu kadar sayfa okunur.
    static let maximumPages = 5
    private static let parallelCategories = 4
    /// Yayın komutu diske yazılamayan öğelerin kimliği bununla başlar.
    private static let hiddenPrefix = "#"

    private struct Session {
        let endpoint: String
        let token: String
    }

    private let account: StalkerAccount
    private let http: any HTTPFetching
    private var session: Session?
    /// İçinde sunucu adresi ve kullanıcı bilgisi bulunan komutlar yalnızca bellekte durur.
    private var commands: [String: String] = [:]
    private var details: [String: Record] = [:]

    public init(account: StalkerAccount, http: any HTTPFetching) {
        self.account = account
        self.http = http
    }

    /// MAC adresinin portalda tanımlı ve açık olduğunu doğrular.
    public func authenticate() async throws {
        let profile: Reply<Profile> = try await request("stb", "get_profile", [("hd", "1"), ("auth_second_step", "1")])
        if let message = profile.js.blockMessage { throw SourceError.accountInactive(status: message) }
        let genres: Reply<Records<GenreRecord>> = try await request("itv", "get_genres")
        guard !genres.js.elements.isEmpty else { throw SourceError.invalidCredentials }
    }

    // MARK: - Listeler

    public func catalog(for kind: MediaKind) async throws -> Catalog {
        kind == .live ? try await channels() : try await library(kind)
    }

    private func channels() async throws -> Catalog {
        async let genres: Reply<Records<GenreRecord>> = request("itv", "get_genres")
        async let channels: Reply<Records<Record>> = request("itv", "get_all_channels")
        return Catalog(
            categories: categories(try await genres), items: try await channels.js.elements.map { item($0, kind: .live) })
    }

    private func library(_ kind: MediaKind) async throws -> Catalog {
        let type = kind == .movie ? "vod" : "series"
        let genres: Reply<Records<GenreRecord>> = try await request(type, "get_categories")
        let categories = categories(genres)
        var pages: [String: [Record]] = [:]
        try await withThrowingTaskGroup(of: (String, [Record]).self) { group in
            var waiting = categories.makeIterator()
            for _ in 0..<Self.parallelCategories {
                if let next = waiting.next() { group.addTask { (next.id, try await self.newest(type, in: next.id)) } }
            }
            while let (id, records) = try await group.next() {
                pages[id] = records
                if let next = waiting.next() { group.addTask { (next.id, try await self.newest(type, in: next.id)) } }
            }
        }
        let items = categories.flatMap { category in
            // Bazı portallar dizileri film listesinin içinde verir, bunlar film gibi açılamaz.
            (pages[category.id] ?? []).filter { kind == .series || !$0.isSeries }
                .map { item($0, kind: kind, categoryID: category.id) }
        }
        var seen = Set<String>()
        return Catalog(categories: categories, items: items.filter { seen.insert($0.id).inserted })
    }

    private func newest(_ type: String, in category: String) async throws -> [Record] {
        var records: [Record] = []
        for page in 1...Self.maximumPages {
            let reply: Reply<Records<Record>> = try await request(
                type, "get_ordered_list", [("category", category), ("sortby", "added"), ("p", String(page))])
            records += reply.js.elements
            if reply.js.elements.isEmpty || records.count >= reply.js.total ?? .max { break }
        }
        return records
    }

    /// "Tümü" bütün kategorilerin toplamıdır, ayrı kategori olarak gösterilmez.
    private func categories(_ genres: Reply<Records<GenreRecord>>) -> [MediaCategory] {
        genres.js.elements.filter { $0.id != "*" }.map { MediaCategory(id: $0.id, name: $0.name) }
    }

    private func item(_ record: Record, kind: MediaKind, categoryID: String? = nil) -> MediaItem {
        let id = "\(kind.rawValue)-\(record.id)"
        if kind != .live { details[id] = record }
        return MediaItem(
            id: id,
            kind: kind,
            name: record.name,
            artworkURL: artwork(record),
            categoryID: categoryID ?? record.genreID ?? Catalog.uncategorizedID,
            remoteID: kind == .live ? Int(record.id) : nil,
            genres: record.genres.map(Genre.all(in:)) ?? [],
            addonID: kind == .series ? record.id : storable(record.command ?? "", id: id),
            addedAt: nil
        )
    }

    private func artwork(_ record: Record) -> URL? {
        guard let image = record.image else { return nil }
        if let url = URL(webAddress: image) { return url }
        if image.hasPrefix("/") {
            return URL(string: image, relativeTo: account.portal)?.absoluteURL
        }
        return URL(string: "\(account.base)/misc/logos/320/\(image.percentEncoded)")
    }

    /// Gerçek yayın adresi taşıyan komut parola içerebilir. Yerine yalnızca öğenin kimliği yazılır.
    private func storable(_ command: String, id: String) -> String {
        if let url = Self.streamURL(in: command), url.host != "localhost" {
            commands[id] = command
            return Self.hiddenPrefix + id
        }
        return command
    }

    // MARK: - Ayrıntılar

    public func movieDetails(_ item: MediaItem) -> MovieDetails {
        let record = details[item.id]
        return MovieDetails(
            plot: record?.plot, genre: record?.genres, releaseDate: record?.year,
            duration: record?.minutes.map { tr("\($0) dk") }, cast: record?.cast, originalName: record?.originalName)
    }

    public func seriesDetails(_ item: MediaItem) async throws -> SeriesDetails {
        let reply: Reply<Records<Record>> = try await request(
            "series", "get_ordered_list",
            [("movie_id", item.addonID ?? ""), ("season_id", "0"), ("episode_id", "0"), ("p", "1")])
        let seasons = reply.js.elements.enumerated().compactMap { index, record -> Season? in
            guard !record.episodes.isEmpty, let command = record.command else { return nil }
            let digits = record.name.split { !$0.isNumber }.first.flatMap { Int($0) }
            let number = digits ?? index + 1
            return Season(
                number: number,
                episodes: record.episodes.sorted().map { episode in
                    Episode(
                        id: number * 10_000 + episode, number: episode, title: tr("\(episode). bölüm"), fileExtension: "",
                        duration: nil, addonID: "\(episode)|\(command)", season: number)
                })
        }
        let record = details[item.id]
        return SeriesDetails(
            plot: record?.plot, genre: record?.genres, seasons: seasons.sorted { $0.number < $1.number },
            originalName: record?.originalName, cast: record?.cast)
    }

    /// Şu anki ve sonraki programlar, başlangıç saatine göre sıralı.
    public func programmes(channelID: Int) async throws -> [Programme] {
        let reply: Reply<Records<ProgrammeRecord>> = try await request(
            "itv", "get_short_epg", [("ch_id", String(channelID)), ("size", "4")])
        return reply.js.elements.map(\.programme).sorted { $0.start < $1.start }
    }

    // MARK: - Yayın adresi

    public func streamURL(for item: MediaItem) async throws -> URL {
        guard var command = item.addonID else { throw SourceError.unexpectedResponse }
        if command.hasPrefix(Self.hiddenPrefix) {
            // Uygulama yeni açıldıysa komut, liste yeniden okununca gelir.
            if commands[item.id] == nil { _ = try await catalog(for: item.kind) }
            guard let known = commands[item.id] else { throw SourceError.unexpectedResponse }
            command = known
        }
        return try await createLink(command, type: item.kind == .live ? "itv" : "vod", episode: 0)
    }

    public func streamURL(for episode: Episode) async throws -> URL {
        guard let parts = episode.addonID?.split(separator: "|", maxSplits: 1), parts.count == 2 else {
            throw SourceError.unexpectedResponse
        }
        return try await createLink(String(parts[1]), type: "vod", episode: episode.number)
    }

    private func createLink(_ command: String, type: String, episode: Int) async throws -> URL {
        let reply: Reply<Link> = try await request(
            type, "create_link",
            [("cmd", command), ("series", String(episode)), ("forced_storage", "0"), ("disable_ad", "0")])
        guard let url = reply.js.command.flatMap(Self.streamURL(in:)), url.host != "localhost" else {
            throw SourceError.accountInactive(status: reply.js.error ?? tr("yayın adresi verilmedi"))
        }
        return url
    }

    /// Komut "ffmpeg http://…" biçimindedir, baştaki sözcük kutunun oynatıcısını seçer.
    static func streamURL(in command: String) -> URL? {
        command.split(separator: " ").first { $0.contains("://") }.flatMap { URL(string: String($0)) }
    }

    // MARK: - Bağlantı

    private func request<Body: Decodable & Sendable>(
        _ type: String, _ action: String, _ parameters: [(String, String)] = []
    ) async throws -> Reply<Body> {
        let current = try await connect()
        if let reply: Reply<Body> = try await send(type, action, parameters, over: current) { return reply }
        // Anahtarın süresi dolduğunda portal JSON yerine düz yazı döndürür. Bir kez yenilenir.
        if session?.token == current.token { session = nil }
        guard let reply: Reply<Body> = try await send(type, action, parameters, over: try await connect()) else {
            throw SourceError.invalidCredentials
        }
        return reply
    }

    private func connect() async throws -> Session {
        if let session { return session }
        var failure: any Error = SourceError.unexpectedResponse
        for endpoint in account.endpoints {
            do {
                let empty = Session(endpoint: endpoint, token: "")
                let reply: Reply<Handshake>? = try await send("stb", "handshake", [("token", "")], over: empty)
                guard let token = reply?.js.token else { continue }
                // Beklerken başka bir istek anahtarı almış olabilir, portal yalnızca sonuncusunu kabul eder.
                let connected = Session(endpoint: endpoint, token: token)
                session = connected
                return connected
            } catch let error as SourceError {
                failure = error
                // Sunucuya hiç ulaşılamıyorsa öbür adresleri denemek yalnızca bekletir.
                if error == .unreachable || error == .secureConnectionFailed { throw error }
            }
        }
        throw failure
    }

    /// Yanıt çözülemezse `nil`.
    private func send<Body: Decodable & Sendable>(
        _ type: String, _ action: String, _ parameters: [(String, String)], over session: Session
    ) async throws -> Reply<Body>? {
        let query = [("type", type), ("action", action)] + parameters + [("JsHttpRequest", "1-xml")]
        guard let url = URL(string: "\(session.endpoint)?\(query.urlQuery)") else { throw SourceError.invalidAddress }
        var headers = [
            "User-Agent": "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3",
            "X-User-Agent": "Model: MAG250; Link: WiFi",
            "Referer": "\(account.base)/c/",
            "Cookie": "mac=\(account.mac.percentEncoded); stb_lang=en; timezone=Europe%2FIstanbul",
        ]
        if !session.token.isEmpty { headers["Authorization"] = "Bearer \(session.token)" }
        let data = try await http.data(for: HTTPRequest(url: url, headers: headers))
        return try? JSONDecoder().decode(Reply<Body>.self, from: data)
    }
}

// MARK: - Portal yanıtları

private struct Reply<Body: Decodable & Sendable>: Decodable, Sendable {
    let js: Body
}

private struct Handshake: Decodable, Sendable {
    let token: String?
}

private struct Profile: Decodable, Sendable {
    let blockMessage: String?

    enum CodingKeys: String, CodingKey { case blockMessage = "block_msg" }

    init(from decoder: any Decoder) throws {
        blockMessage = try? decoder.container(keyedBy: CodingKeys.self).text(.blockMessage)
    }
}

private struct Link: Decodable, Sendable {
    let command: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case command = "cmd"
        case error
    }

    init(from decoder: any Decoder) throws {
        let values = try? decoder.container(keyedBy: CodingKeys.self)
        command = values?.text(.command)
        error = values?.text(.error)
    }
}

/// Liste ya doğrudan ya da `data` alanında gelir.
private struct Records<Element: Decodable & Sendable>: Decodable, Sendable {
    let elements: [Element]
    let total: Int?

    enum CodingKeys: String, CodingKey {
        case data
        case total = "total_items"
    }

    init(from decoder: any Decoder) throws {
        if let values = try? decoder.container(keyedBy: CodingKeys.self) {
            elements = try values.decodeIfPresent(LossyList<Element>.self, forKey: .data)?.elements ?? []
            total = values.integer(.total)
        } else {
            elements = try LossyList<Element>(from: decoder).elements
            total = nil
        }
    }
}

private struct GenreRecord: Decodable, Sendable {
    let id: String
    let name: String

    enum CodingKeys: String, CodingKey { case id, title, name }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = values.text(.id) else { throw SourceError.unexpectedResponse }
        self.id = id
        name = values.text(.title) ?? values.text(.name) ?? tr("Adsız kategori")
    }
}

private struct Record: Decodable, Sendable {
    let id: String
    let name: String
    let command: String?
    let image: String?
    let genreID: String?
    let isSeries: Bool
    let episodes: [Int]
    let plot: String?
    let genres: String?
    let year: String?
    let minutes: Int?
    let cast: String?
    let originalName: String?

    enum CodingKeys: String, CodingKey {
        case id, name, cmd, logo, series, description, year, time, actors
        case genreID = "tv_genre_id"
        case screenshot = "screenshot_uri"
        case isSeries = "is_series"
        case genres = "genres_str"
        case originalName = "o_name"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = values.text(.id) else { throw SourceError.unexpectedResponse }
        self.id = id
        name = values.text(.name) ?? tr("Adsız yayın")
        command = values.text(.cmd)
        image = values.text(.logo) ?? values.text(.screenshot)
        genreID = values.text(.genreID)
        isSeries = values.integer(.isSeries) == 1
        episodes = ((try? values.decode(LossyList<Number>.self, forKey: .series))?.elements ?? []).map(\.value)
        plot = values.text(.description)
        genres = values.text(.genres)
        year = values.text(.year)
        minutes = values.integer(.time)
        cast = values.text(.actors)
        originalName = values.text(.originalName)
    }
}

/// Sayı ya da tırnak içinde sayı.
private struct Number: Decodable, Sendable {
    let value: Int

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            value = number
        } else if let number = Int(try container.decode(String.self)) {
            value = number
        } else {
            throw SourceError.unexpectedResponse
        }
    }
}

private struct ProgrammeRecord: Decodable, Sendable {
    let programme: Programme

    enum CodingKeys: String, CodingKey {
        case name
        case start = "start_timestamp"
        case stop = "stop_timestamp"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard let title = values.text(.name), let start = values.integer(.start), let stop = values.integer(.stop),
            stop > start
        else { throw SourceError.unexpectedResponse }
        programme = Programme(
            title: title, start: Date(timeIntervalSince1970: TimeInterval(start)),
            end: Date(timeIntervalSince1970: TimeInterval(stop)))
    }
}
