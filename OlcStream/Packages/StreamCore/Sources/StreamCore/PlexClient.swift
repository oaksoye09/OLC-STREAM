import Foundation

/// Plex'e bağlanan bu uygulama kurulumu. Kimlik bir kez üretilir ve saklanır.
public struct PlexDevice: Hashable, Codable, Sendable {
    public let clientID: String

    public init(clientID: String = UUID().uuidString) {
        self.clientID = clientID
    }

    var parameters: [(String, String)] {
        [
            ("X-Plex-Client-Identifier", clientID),
            ("X-Plex-Product", "Olc Stream"),
            ("X-Plex-Platform", "iOS"),
            ("X-Plex-Device", "iPhone"),
        ]
    }
}

/// Kullanıcının Plex hesabından erişebildiği tek bir sunucu.
public struct PlexAccess: Hashable, Codable, Sendable {
    public let device: PlexDevice
    public let userToken: String
    public let serverID: String

    public init(device: PlexDevice, userToken: String, serverID: String) {
        self.device = device
        self.userToken = userToken
        self.serverID = serverID
    }
}

/// Plex'in tarayıcıda onaylanan giriş akışı. Parola uygulamaya hiç girilmez.
public struct PlexSignIn: Sendable {
    public struct Pin: Decodable, Sendable {
        let id: Int
        let code: String
    }

    public struct Server: Hashable, Sendable {
        public let id: String
        public let name: String
    }

    public let device: PlexDevice
    private let http: any HTTPFetching

    public init(device: PlexDevice, http: any HTTPFetching) {
        self.device = device
        self.http = http
    }

    public func requestPin() async throws -> Pin {
        try await http.plex("https://plex.tv/api/v2/pins?strong=true", method: "POST", device: device)
    }

    /// Kullanıcının tarayıcıda açıp onaylayacağı resmi Plex sayfası.
    public func approvalPage(for pin: Pin) -> URL {
        let query = [
            ("clientID", device.clientID), ("code", pin.code), ("context[device][product]", "Olc Stream"),
        ].urlQuery
        return URL(string: "https://app.plex.tv/auth#?\(query)")!
    }

    /// Kullanıcı henüz onaylamadıysa `nil`.
    public func userToken(for pin: Pin) async throws -> String? {
        struct Answer: Decodable { let authToken: String? }
        let answer: Answer = try await http.plex("https://plex.tv/api/v2/pins/\(pin.id)", device: device)
        return answer.authToken.flatMap { $0.isEmpty ? nil : $0 }
    }

    public func servers(userToken: String) async throws -> [Server] {
        try await PlexResource.servers(userToken: userToken, device: device, http: http)
            .map { Server(id: $0.clientIdentifier, name: $0.name) }
    }
}

/// Kullanıcının kendi sunucusundan telefona indirilecek dosya.
public struct ServerFile: Sendable {
    public let request: HTTPRequest
    public let fileExtension: String
    /// Bayt olarak.
    public let size: Int64?
}

/// Bağlantısı kurulmuş Plex sunucusu.
public struct PlexClient: Sendable {
    private static let pageSize = 500

    public let server: URL
    let device: PlexDevice
    let token: String
    let http: any HTTPFetching

    /// Sunucunun o an ulaşılabilen adresini bulur. Ev ağı ve doğrudan bağlantı, Plex aktarmasından önce denenir.
    public static func connect(_ access: PlexAccess, http: any HTTPFetching) async throws -> PlexClient {
        let servers = try await PlexResource.servers(userToken: access.userToken, device: access.device, http: http)
        guard let resource = servers.first(where: { $0.clientIdentifier == access.serverID }) else {
            throw SourceError.unreachable
        }
        let token = resource.accessToken ?? access.userToken
        return try await withThrowingTaskGroup(of: PlexClient?.self) { group in
            for connection in resource.connections {
                guard let server = URL(webAddress: connection.uri) else { continue }
                group.addTask {
                    if connection.relay == true { try await Task.sleep(for: .seconds(3)) }
                    let client = PlexClient(server: server, device: access.device, token: token, http: http)
                    return try? await client.checkIdentity(access.serverID) ? client : nil
                }
            }
            while let client = try await group.next() {
                if let client {
                    group.cancelAll()
                    return client
                }
            }
            throw SourceError.unreachable
        }
    }

    private func checkIdentity(_ serverID: String) async throws -> Bool {
        struct Identity: Decodable { let machineIdentifier: String }
        let identity: PlexContainer<Identity> = try await fetch("/identity")
        return identity.content.machineIdentifier == serverID
    }

    // MARK: - İçerik

    /// Plex kitaplıkları kategori, içeriklerin Plex'teki türleri tür olur.
    public func catalog(for kind: MediaKind) async throws -> Catalog {
        guard kind != .live else { return Catalog(categories: [], items: []) }
        let sections: PlexContainer<PlexDirectories> = try await fetch("/library/sections")
        let wanted = sections.content.directories.filter { $0.type == (kind == .movie ? "movie" : "show") }
        var items: [MediaItem] = []
        for section in wanted {
            items += try await allItems(inSection: section.key).compactMap { record in
                guard let id = Int(record.ratingKey) else { return nil }
                return MediaItem(
                    id: "\(kind.rawValue)-\(id)",
                    kind: kind,
                    name: record.title,
                    artworkURL: record.thumb.flatMap(address(path:)),
                    categoryID: section.key,
                    remoteID: id,
                    genres: record.genres.flatMap(Genre.all(in:)).uniqued,
                    addedAt: record.addedAt
                )
            }
        }
        return Catalog(categories: wanted.map { MediaCategory(id: $0.key, name: $0.title) }, items: items)
    }

    private func allItems(inSection key: String) async throws -> [PlexRecord] {
        var records: [PlexRecord] = []
        while true {
            let page: PlexContainer<PlexRecords> = try await fetch(
                "/library/sections/\(key)/all",
                headers: [
                    ("X-Plex-Container-Start", String(records.count)),
                    ("X-Plex-Container-Size", String(Self.pageSize)),
                ])
            records += page.content.records
            if page.content.records.isEmpty || records.count >= page.content.totalSize ?? 0 { return records }
        }
    }

    public func movieDetails(id: Int) async throws -> MovieDetails {
        let record = try await record(id: id)
        return MovieDetails(
            plot: record.summary, genre: record.genreText, releaseDate: record.year.map(String.init),
            duration: record.durationText, cast: record.castText)
    }

    public func seriesDetails(id: Int) async throws -> SeriesDetails {
        async let show = record(id: id)
        let leaves: PlexContainer<PlexRecords> = try await fetch("/library/metadata/\(id)/allLeaves")
        let bySeason = Dictionary(grouping: leaves.content.records) { $0.parentIndex ?? 0 }
        let seasons = bySeason.keys.sorted().map { number in
            Season(
                number: number,
                episodes: bySeason[number, default: []].compactMap { record in
                    Int(record.ratingKey).map {
                        Episode(
                            id: $0, number: record.index ?? 0, title: record.title, fileExtension: "",
                            duration: record.durationText, season: number, plot: record.summary)
                    }
                })
        }
        return SeriesDetails(
            plot: try await show.summary, genre: try await show.genreText, seasons: seasons, cast: try await show.castText)
    }

    private func record(id: Int) async throws -> PlexRecord {
        let answer: PlexContainer<PlexRecords> = try await fetch("/library/metadata/\(id)")
        guard let record = answer.content.records.first else { throw SourceError.unexpectedResponse }
        return record
    }

    // MARK: - Oynatma

    /// Sunucudan iPhone'un açabildiği HLS yayınını ister. Dosya MKV olsa da sunucu dönüştürür.
    public func playbackURL(id: Int) async throws -> URL {
        let session = UUID().uuidString
        let parameters: [(String, String)] =
            [
                ("path", "/library/metadata/\(id)"), ("mediaIndex", "0"), ("partIndex", "0"), ("protocol", "hls"),
                ("fastSeek", "1"), ("directPlay", "0"), ("directStream", "1"), ("directStreamAudio", "1"),
                ("session", session), ("transcodeSessionId", session), ("X-Plex-Session-Identifier", session),
                ("X-Plex-Client-Profile-Name", "Generic"),
                (
                    "X-Plex-Client-Profile-Extra",
                    "add-transcode-target(type=videoProfile&context=streaming&protocol=hls"
                        + "&container=mpegts&videoCodec=h264&audioCodec=aac,ac3,eac3)"
                ),
            ] + device.parameters
        let query = parameters.urlQuery

        let decision: PlexContainer<PlexDecision> = try await fetch("/video/:/transcode/universal/decision?\(query)")
        guard decision.content.isPlayable else {
            throw SourceError.playbackRefused(reason: decision.content.reason ?? "")
        }
        // Oynatıcı başlık gönderemediği için anahtar bu adreste taşınır. Adres hiçbir yere kaydedilmez.
        let suffix = "/video/:/transcode/universal/start.m3u8?\(query)&" + [("X-Plex-Token", token)].urlQuery
        guard let url = address(path: suffix) else { throw SourceError.unexpectedResponse }
        return url
    }

    /// Sunucunun bulduğu jenerikler. Plex bunları yalnızca Plex Pass'li sunucularda çıkarır.
    public func skips(id: Int) async -> [SkipSpan] {
        guard let answer: PlexContainer<PlexMarkers> = try? await fetch("/library/metadata/\(id)?includeMarkers=1") else { return [] }
        return answer.content.markers.compactMap { marker in
            guard let kind: SkipSpan.Kind = ["intro": .intro, "credits": .credits][marker.type] else { return nil }
            return SkipSpan(kind: kind, start: Double(marker.startTimeOffset) / 1000, end: Double(marker.endTimeOffset) / 1000)
        }
    }

    /// Filmin veya bölümün sunucudaki dosyası. Anahtar adreste değil başlıkta taşınır.
    public func file(id: Int) async throws -> ServerFile {
        guard let part = try await record(id: id).parts.first, let url = address(path: part.key + "?download=1") else {
            throw SourceError.unexpectedResponse
        }
        let headers = device.parameters + [("X-Plex-Token", token)]
        let ending = URL(filePath: part.file ?? part.key).pathExtension.lowercased()
        return ServerFile(
            request: HTTPRequest(url: url, headers: Dictionary(headers) { first, _ in first }),
            fileExtension: ending.isEmpty ? "mp4" : ending, size: part.size)
    }

    /// Afiş adresleri anahtarsız saklanır, gösterilirken eklenir.
    public func authorized(_ artwork: URL) -> URL {
        guard artwork.host == server.host, artwork.port == server.port else { return artwork }
        let separator = artwork.query == nil ? "?" : "&"
        return URL(string: artwork.absoluteString + separator + [("X-Plex-Token", token)].urlQuery) ?? artwork
    }

    private func address(path: String) -> URL? {
        URL(webAddress: server.absoluteString + path)
    }

    private func fetch<Response: Decodable>(
        _ path: String, headers: [(String, String)] = []
    ) async throws -> Response {
        try await http.plex(server.absoluteString + path, device: device, token: token, headers: headers)
    }
}

// MARK: - Sunucu yanıtları

private struct PlexResource: Decodable, Sendable {
    struct Connection: Decodable, Sendable {
        let uri: String
        let relay: Bool?
    }

    let name: String
    let clientIdentifier: String
    let provides: String
    let accessToken: String?
    let connections: [Connection]

    static func servers(
        userToken: String, device: PlexDevice, http: any HTTPFetching
    ) async throws -> [PlexResource] {
        let resources: LossyList<PlexResource> = try await http.plex(
            "https://clients.plex.tv/api/v2/resources?includeHttps=1&includeRelay=1", device: device, token: userToken)
        return resources.elements.filter { $0.provides.split(separator: ",").contains("server") }
    }
}

private struct PlexContainer<Content: Decodable>: Decodable {
    let content: Content

    enum CodingKeys: String, CodingKey { case content = "MediaContainer" }
}

private struct PlexDirectories: Decodable {
    struct Directory: Decodable {
        let key: String
        let type: String
        let title: String
    }

    let directories: [Directory]

    enum CodingKeys: String, CodingKey { case directories = "Directory" }

    init(from decoder: any Decoder) throws {
        directories = try decoder.container(keyedBy: CodingKeys.self).list(.directories, of: Directory.self)
    }
}

private struct PlexRecords: Decodable {
    let totalSize: Int?
    let records: [PlexRecord]

    enum CodingKeys: String, CodingKey {
        case totalSize
        case records = "Metadata"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        totalSize = values.integer(.totalSize)
        records = values.list(.records, of: PlexRecord.self)
    }
}

private struct PlexMarkers: Decodable {
    struct Marker: Decodable {
        let type: String
        let startTimeOffset: Int
        let endTimeOffset: Int
    }
    private struct Record: Decodable {
        let Marker: LossyList<Marker>?
    }

    let markers: [Marker]

    private enum CodingKeys: String, CodingKey { case Metadata }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        markers = try values.decode(LossyList<Record>.self, forKey: .Metadata).elements.flatMap { $0.Marker?.elements ?? [] }
    }
}

private struct PlexRecord: Decodable {
    private struct Tag: Decodable { let tag: String }
    private struct Media: Decodable {
        let parts: [Part]
        enum CodingKeys: String, CodingKey { case parts = "Part" }
    }
    struct Part: Decodable {
        let key: String
        let file: String?
        let size: Int64?
    }

    let parts: [Part]
    let ratingKey: String
    let title: String
    let summary: String?
    let thumb: String?
    let year: Int?
    let index: Int?
    let parentIndex: Int?
    let addedAt: Int?
    let genres: [String]
    private let durationMilliseconds: Int?
    private let cast: [String]

    enum CodingKeys: String, CodingKey {
        case ratingKey, title, summary, thumb, year, index, parentIndex, duration, addedAt
        case genres = "Genre"
        case cast = "Role"
        case media = "Media"
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        ratingKey = try values.decode(String.self, forKey: .ratingKey)
        title = values.text(.title) ?? tr("Adsız içerik")
        summary = values.text(.summary)
        thumb = values.text(.thumb)
        year = values.integer(.year)
        index = values.integer(.index)
        parentIndex = values.integer(.parentIndex)
        addedAt = values.integer(.addedAt)
        durationMilliseconds = values.integer(.duration)
        genres = values.list(.genres, of: Tag.self).map(\.tag)
        cast = values.list(.cast, of: Tag.self).map(\.tag)
        parts = values.list(.media, of: Media.self).flatMap(\.parts)
    }

    var durationText: String? { durationMilliseconds.map { tr("\(max($0 / 60_000, 1)) dk") } }
    var genreText: String? { genres.isEmpty ? nil : genres.joined(separator: ", ") }
    var castText: String? { cast.isEmpty ? nil : cast.prefix(12).joined(separator: ", ") }
}

private struct PlexDecision: Decodable {
    let generalDecisionCode: Int?
    let generalDecisionText: String?
    let transcodeDecisionCode: Int?
    let transcodeDecisionText: String?

    /// Plex'te 1000'li kodlar oynatılabilir, 2000 ve üstü hata demektir.
    var isPlayable: Bool { (transcodeDecisionCode ?? generalDecisionCode).map { (1000..<2000).contains($0) } ?? true }
    var reason: String? { transcodeDecisionText ?? generalDecisionText }
}

extension HTTPFetching {
    fileprivate func plex<Response: Decodable>(
        _ address: String, method: String = "GET", device: PlexDevice, token: String? = nil,
        headers: [(String, String)] = []
    ) async throws -> Response {
        guard let url = URL(string: address) else { throw SourceError.invalidAddress }
        var fields = headers + device.parameters + [("Accept", "application/json")]
        if let token { fields.append(("X-Plex-Token", token)) }
        let data = try await data(
            for: HTTPRequest(url: url, method: method, headers: Dictionary(fields) { first, _ in first }))
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw SourceError.unexpectedResponse
        }
    }
}

extension Array where Element: Hashable {
    public var uniqued: [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
