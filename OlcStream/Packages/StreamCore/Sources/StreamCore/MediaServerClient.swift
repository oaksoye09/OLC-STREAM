import Foundation

/// Jellyfin veya Emby sunucusuna giriş yapılınca alınan izin. Parola saklanmaz.
public struct MediaServerAccess: Hashable, Codable, Sendable {
    public let server: URL
    public let userID: String
    public let token: String
    public let deviceID: String
}

/// Atlanabilecek bölüm, saniye olarak.
public struct SkipSpan: Hashable, Sendable {
    public enum Kind: Sendable { case intro, recap, credits }

    public let kind: Kind
    public let start: Double
    public let end: Double

    public init(kind: Kind, start: Double, end: Double) {
        self.kind = kind
        self.start = start
        self.end = end
    }
}

/// Jellyfin ile Emby aynı kökten gelir, kullanılan adresler ikisinde de aynıdır.
public struct MediaServerClient: Sendable {
    private static let pageSize = 500

    let access: MediaServerAccess
    let http: any HTTPFetching

    public init(access: MediaServerAccess, http: any HTTPFetching) {
        self.access = access
        self.http = http
    }

    /// "sunucu.com:8096" gibi yazılan adres. Ev ağındaki sunucular çoğunlukla şifresizdir.
    public static func address(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty else { return nil }
        return URL(webAddress: text.contains("://") ? text : "http://\(text)")
    }

    public static func signIn(
        server: URL, username: String, password: String, deviceID: String = UUID().uuidString, http: any HTTPFetching
    ) async throws -> MediaServerAccess {
        struct Answer: Decodable {
            struct User: Decodable { let Id: String }
            let User: User
            let AccessToken: String
        }
        guard let url = URL(webAddress: server.absoluteString + "/Users/AuthenticateByName") else { throw SourceError.invalidAddress }
        let body = try JSONEncoder().encode(["Username": username, "Pw": password])
        var headers = headers(deviceID: deviceID, token: nil)
        headers["Content-Type"] = "application/json"
        let data = try await http.data(for: HTTPRequest(url: url, method: "POST", headers: headers, body: body))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw SourceError.unexpectedResponse }
        return MediaServerAccess(server: server, userID: answer.User.Id, token: answer.AccessToken, deviceID: deviceID)
    }

    private static func headers(deviceID: String, token: String?) -> [String: String] {
        var facts = #"Client="Olc Stream", Device="iPhone", DeviceId="\#(deviceID)", Version="1.0""#
        if let token { facts += #", Token="\#(token)""# }
        var headers = ["Accept": "application/json", "Authorization": "MediaBrowser \(facts)", "X-Emby-Authorization": "MediaBrowser \(facts)"]
        if let token { headers["X-Emby-Token"] = token }
        return headers
    }

    // MARK: - İçerik

    public func catalog(for kind: MediaKind) async throws -> Catalog {
        guard kind != .live else { return Catalog(categories: [], items: []) }
        let views: Page = try await fetch("/Users/\(access.userID)/Views")
        // Türü yazmayan kitaplık karışıktır, iki bölümde de bakılır.
        let wanted = views.Items.elements.filter { [kind == .movie ? "movies" : "tvshows", nil, "mixed"].contains($0.CollectionType) }
        var items: [MediaItem] = []
        var filled: [MediaCategory] = []
        for view in wanted {
            let records = try await allItems(in: view.Id, type: kind == .movie ? "Movie" : "Series")
            guard !records.isEmpty else { continue }
            filled.append(MediaCategory(id: view.Id, name: view.Name ?? tr("Kitaplık")))
            items += records.map { record in
                MediaItem(
                    id: "\(kind.rawValue)-\(record.Id)", kind: kind, name: record.Name ?? tr("Adsız içerik"), artworkURL: picture(of: record.Id),
                    categoryID: view.Id, genres: (record.Genres ?? []).flatMap(Genre.all(in:)).uniqued, addonID: record.Id,
                    addedAt: record.added)
            }
        }
        return Catalog(categories: filled, items: items)
    }

    private func allItems(in library: String, type: String) async throws -> [Record] {
        var records: [Record] = []
        while true {
            let query = [
                ("UserId", access.userID), ("ParentId", library), ("Recursive", "true"), ("IncludeItemTypes", type),
                ("Fields", "Genres,DateCreated"), ("SortBy", "SortName"), ("StartIndex", String(records.count)), ("Limit", String(Self.pageSize)),
            ].urlQuery
            let page: Page = try await fetch("/Items?\(query)")
            records += page.Items.elements
            if page.Items.elements.isEmpty || records.count >= page.TotalRecordCount ?? 0 { return records }
        }
    }

    public func movieDetails(id: String) async throws -> MovieDetails {
        let record = try await record(id)
        return MovieDetails(
            plot: record.Overview, genre: record.genreText, releaseDate: record.ProductionYear.map(String.init),
            duration: record.durationText, cast: record.castText)
    }

    public func seriesDetails(id: String) async throws -> SeriesDetails {
        async let show = record(id)
        let query = [("UserId", access.userID), ("Fields", "Overview")].urlQuery
        let page: Page = try await fetch("/Shows/\(id)/Episodes?\(query)")
        let bySeason = Dictionary(grouping: page.Items.elements) { $0.ParentIndexNumber ?? 0 }
        var number = 0
        let seasons = bySeason.keys.sorted().map { season in
            Season(
                number: season,
                episodes: bySeason[season, default: []].map { record in
                    number += 1
                    return Episode(
                        id: number, number: record.IndexNumber ?? 0, title: record.Name ?? tr("Bölüm"), fileExtension: "",
                        duration: record.durationText, addonID: record.Id, season: season, plot: record.Overview)
                })
        }
        return SeriesDetails(plot: try await show.Overview, genre: try await show.genreText, seasons: seasons, cast: try await show.castText)
    }

    private func record(_ id: String) async throws -> Record {
        let query = [("UserId", access.userID), ("Ids", id), ("Fields", "Overview,Genres,People,MediaSources")].urlQuery
        let page: Page = try await fetch("/Items?\(query)")
        guard let record = page.Items.elements.first else { throw SourceError.unexpectedResponse }
        return record
    }

    private func picture(of id: String) -> URL? {
        URL(webAddress: access.server.absoluteString + "/Items/\(id)/Images/Primary?maxWidth=400")
    }

    // MARK: - Oynatma

    /// Önce dosyanın kendisi, sonra sunucunun dönüştürdüğü hâli.
    /// Oynatıcı başlık gönderemediği için anahtar adreste taşınır. Adres hiçbir yere kaydedilmez.
    public func streams(id: String) async throws -> [StreamChoice] {
        let record = try await record(id)
        let source = record.MediaSources?.elements.first
        let sourceID = source?.Id ?? id
        let container = source?.fileExtension ?? "mp4"
        let shared = [("MediaSourceId", sourceID), ("DeviceId", access.deviceID), ("api_key", access.token)]
        let original = "/Videos/\(id)/stream.\(container)?" + ([("static", "true")] + shared).urlQuery
        let converted = "/Videos/\(id)/master.m3u8?"
            + (shared + [
                ("PlaySessionId", UUID().uuidString), ("VideoCodec", "h264"), ("AudioCodec", "aac,ac3,eac3"), ("VideoBitrate", "12000000"),
                ("AudioBitrate", "384000"), ("SegmentContainer", "ts"), ("TranscodingMaxAudioChannels", "6"),
            ]).urlQuery
        return [(tr("Özgün dosya"), original), (tr("Sunucuda dönüştürülmüş"), converted)].compactMap { name, path in
            URL(webAddress: access.server.absoluteString + path).map { StreamChoice(name: name, url: $0) }
        }
    }

    /// Dosyanın kendisi. Sunucu, kullanıcıya indirme izni verilmediyse 401 veya 403 döner.
    public func file(id: String) async throws -> ServerFile {
        let source = try await record(id).MediaSources?.elements.first
        guard let url = URL(webAddress: access.server.absoluteString + "/Items/\(id)/Download") else { throw SourceError.invalidAddress }
        return ServerFile(
            request: HTTPRequest(url: url, headers: Self.headers(deviceID: access.deviceID, token: access.token)),
            fileExtension: source?.fileExtension ?? "mp4", size: source?.Size)
    }

    /// Jellyfin'in bildirdiği jenerik ve özetler. Emby'de bu adres yoktur, boş döner.
    public func skips(id: String) async -> [SkipSpan] {
        struct Answer: Decodable { let Items: LossyList<Segment> }
        struct Segment: Decodable {
            let `Type`: String
            let StartTicks: Int64
            let EndTicks: Int64
        }
        guard let answer: Answer = try? await fetch("/MediaSegments/\(id)") else { return [] }
        return answer.Items.elements.compactMap { segment in
            let kind: SkipSpan.Kind
            switch segment.Type {
            case "Intro": kind = .intro
            case "Recap": kind = .recap
            case "Outro": kind = .credits
            default: return nil
            }
            return SkipSpan(kind: kind, start: Double(segment.StartTicks) / 10_000_000, end: Double(segment.EndTicks) / 10_000_000)
        }
    }

    private func fetch<Response: Decodable>(_ path: String) async throws -> Response {
        guard let url = URL(webAddress: access.server.absoluteString + path) else { throw SourceError.invalidAddress }
        let headers = Self.headers(deviceID: access.deviceID, token: access.token)
        let data = try await http.data(for: HTTPRequest(url: url, headers: headers))
        guard let answer = try? JSONDecoder().decode(Response.self, from: data) else { throw SourceError.unexpectedResponse }
        return answer
    }

    private struct Page: Decodable {
        let Items: LossyList<Record>
        let TotalRecordCount: Int?
    }

    private struct Record: Decodable {
        struct Person: Decodable {
            let Name: String?
            let `Type`: String?
        }
        struct Media: Decodable {
            let Id: String?
            let Container: String?
            let Size: Int64?

            /// Sunucu bazen aynı kabın bütün adlarını yazar: "mov,mp4,m4a".
            var fileExtension: String? { Container?.split(separator: ",").first.map(String.init) }
        }

        let Id: String
        let Name: String?
        let CollectionType: String?
        let Overview: String?
        let Genres: [String]?
        let ProductionYear: Int?
        let RunTimeTicks: Int64?
        let IndexNumber: Int?
        let ParentIndexNumber: Int?
        let DateCreated: String?
        let People: LossyList<Person>?
        let MediaSources: LossyList<Media>?

        var genreText: String? { Genres.flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") } }
        var durationText: String? { RunTimeTicks.map { tr("\(max($0 / 600_000_000, 1)) dk") } }
        var castText: String? {
            let names = (People?.elements ?? []).filter { $0.Type == "Actor" }.compactMap(\.Name)
            return names.isEmpty ? nil : names.prefix(12).joined(separator: ", ")
        }
        /// Saniyenin kesri sunucuya göre değişir, yalnızca ilk 19 harf okunur.
        var added: Int? {
            guard let text = DateCreated, let date = try? Date(String(text.prefix(19)) + "Z", strategy: .iso8601) else { return nil }
            return Int(date.timeIntervalSince1970)
        }
    }
}
