import Foundation

/// Trakt oturumu. Yenileme anahtarı bir kez kullanılır, her yenilemede ikisi de değişir.
public struct TraktTokens: Codable, Equatable, Sendable {
    public let access: String
    public let refresh: String
    public let expires: Date

    public func needsRefresh(at date: Date = .now) -> Bool { expires.timeIntervalSince(date) < 60 * 60 }
}

/// Kullanıcının Trakt sayfasına yazacağı kod.
public struct TraktCode: Equatable, Sendable {
    public let deviceCode: String
    public let userCode: String
    public let page: URL
    public let interval: Int
    public let expires: Date
}

/// Trakt'a bildirilen film veya bölüm. Kimlik, filmin ya da dizinin IMDb kimliğidir.
public struct TraktTitle: Codable, Hashable, Sendable {
    public let imdbID: String
    public let episode: WatchProgress.EpisodeMark?

    public init?(imdbID: String?, episode: WatchProgress.EpisodeMark?) {
        guard let imdbID, imdbID.hasPrefix("tt") else { return nil }
        self.imdbID = imdbID
        self.episode = episode
    }
}

/// İzlendi işaretinin eklenmesi ya da kaldırılması.
public struct TraktMark: Codable, Equatable, Sendable {
    public let title: TraktTitle
    public let isWatched: Bool
    public let date: Date

    public init(title: TraktTitle, isWatched: Bool, date: Date) {
        self.title = title
        self.isWatched = isWatched
        self.date = date
    }
}

public enum TraktError: Error, Equatable, Sendable {
    /// Client ID kabul edilmedi.
    case unknownApp
    case codeExpired
    case denied
}

public struct TraktClient: Sendable {
    public enum Moment: String, Sendable { case start, stop }

    /// Trakt'taki uygulama kaydında da bu adres yazmalıdır.
    public static let redirect = "olcstream://trakt"

    private static let login = "https://auth.trakt.tv/oauth"
    private static let api = "https://api.trakt.tv"
    private let clientID: String
    private let http: any HTTPFetching

    public init(clientID: String, http: any HTTPFetching) {
        self.clientID = clientID
        self.http = http
    }

    // MARK: Bağlanma

    public func code(at date: Date = .now) async throws -> TraktCode {
        struct Answer: Decodable {
            let device_code: String
            let user_code: String
            let verification_url: String
            let expires_in: Int
            let interval: Int
        }
        let data: Data
        do {
            data = try await send(Self.login + "/device/code", body: ["client_id": clientID])
        } catch SourceError.httpStatus(let status) where [400, 403, 404].contains(status) {
            throw TraktError.unknownApp
        } catch SourceError.invalidCredentials {
            throw TraktError.unknownApp
        }
        let answer: Answer = try decode(data)
        guard let page = URL(string: answer.verification_url), page.scheme == "https" else { throw SourceError.unexpectedResponse }
        return TraktCode(
            deviceCode: answer.device_code, userCode: answer.user_code, page: page, interval: max(answer.interval, 1),
            expires: date.addingTimeInterval(Double(answer.expires_in)))
    }

    /// Kod henüz onaylanmadıysa `nil` döner.
    public func tokens(for code: TraktCode) async throws -> TraktTokens? {
        do {
            return try tokens(from: await send(Self.login + "/device/token", body: ["code": code.deviceCode, "client_id": clientID]))
        } catch SourceError.httpStatus(let status) {
            switch status {
            case 400, 429: return nil
            case 404, 409, 410: throw TraktError.codeExpired
            case 418: throw TraktError.denied
            default: throw SourceError.httpStatus(status)
            }
        }
    }

    public func refreshed(_ tokens: TraktTokens) async throws -> TraktTokens {
        try self.tokens(from: await send(Self.login + "/token", body: [
            "refresh_token": tokens.refresh, "client_id": clientID, "redirect_uri": Self.redirect, "grant_type": "refresh_token",
        ]))
    }

    public func revoke(_ tokens: TraktTokens) async throws {
        _ = try await send(Self.login + "/revoke", body: ["token": tokens.access, "client_id": clientID])
    }

    // MARK: İzleme

    /// İzlemenin başladığını ya da bittiğini bildirir. Yüzde 80'den sonra bitince Trakt izlendi sayar.
    public func report(_ moment: Moment, _ title: TraktTitle, percent: Double, _ tokens: TraktTokens) async throws {
        struct Body: Encodable {
            let movie: Item?
            let episode: Item?
            let progress: Double
        }
        var body = Body(movie: Item(ids: IDs(imdb: title.imdbID)), episode: nil, progress: percent)
        if let mark = title.episode {
            let path = "/shows/\(title.imdbID)/seasons/\(mark.season)/episodes/\(mark.number)"
            let found: Item = try decode(await get(path, tokens))
            body = Body(movie: nil, episode: Item(ids: IDs(trakt: found.ids.trakt)), progress: percent)
        }
        do {
            _ = try await post("/scrobble/\(moment.rawValue)", body, tokens)
        } catch SourceError.httpStatus(409) {
            // Az önce zaten işaretlenmiş.
        } catch SourceError.httpStatus(422) where moment == .stop && percent < 80 {
            // Yüzde 1'den az izlenen sayılmaz.
        }
    }

    public func send(_ marks: [TraktMark], _ tokens: TraktTokens) async throws {
        for isWatched in [true, false] {
            let chosen = marks.filter { $0.isWatched == isWatched }
            guard !chosen.isEmpty else { continue }
            _ = try await post(isWatched ? "/sync/history" : "/sync/history/remove", HistoryBody(chosen), tokens)
        }
    }

    /// Dizinin Trakt'ta izlenmiş bölümleri ve izlenme zamanları.
    public func watchedEpisodes(of imdbID: String, _ tokens: TraktTokens) async throws -> [WatchProgress.EpisodeMark: Date] {
        struct Answer: Decodable {
            struct Season: Decodable {
                struct Part: Decodable {
                    let number: Int
                    let completed: Bool
                    let last_watched_at: String?
                }
                let number: Int
                let episodes: [Part]
            }
            let seasons: [Season]
        }
        let answer: Answer = try decode(await get("/shows/\(imdbID)/progress/watched", tokens))
        var found: [WatchProgress.EpisodeMark: Date] = [:]
        for season in answer.seasons {
            for part in season.episodes where part.completed {
                found[.init(season: season.number, number: part.number)] = Self.date(part.last_watched_at) ?? .distantPast
            }
        }
        return found
    }

    /// Filmin Trakt'ta en son izlendiği zaman. İzlenmediyse `nil`.
    public func lastWatch(ofMovie imdbID: String, _ tokens: TraktTokens) async throws -> Date? {
        struct Play: Decodable { let watched_at: String }
        let movie: Item = try decode(await get("/movies/\(imdbID)", tokens))
        guard let id = movie.ids.trakt else { return nil }
        let plays: [Play] = try decode(await get("/sync/history/movies/\(id)?page=1&limit=1", tokens))
        return plays.first.map { Self.date($0.watched_at) ?? .distantPast }
    }

    // MARK: İstekler

    private struct IDs: Codable {
        var trakt: Int?
        var imdb: String?
    }

    private struct Item: Codable { let ids: IDs }

    private struct HistoryBody: Encodable {
        struct Movie: Encodable {
            let ids: IDs
            let watched_at: String?
        }
        struct Part: Encodable {
            let number: Int
            let watched_at: String?
        }
        struct Season: Encodable {
            let number: Int
            let episodes: [Part]
        }
        struct Show: Encodable {
            let ids: IDs
            let seasons: [Season]
        }
        let movies: [Movie]
        let shows: [Show]

        init(_ marks: [TraktMark]) {
            func time(_ mark: TraktMark) -> String? { mark.isWatched ? mark.date.formatted(.iso8601) : nil }
            movies = marks.filter { $0.title.episode == nil }.map { Movie(ids: IDs(imdb: $0.title.imdbID), watched_at: time($0)) }
            shows = marks.compactMap { mark in
                guard let episode = mark.title.episode else { return nil }
                let part = Part(number: episode.number, watched_at: time(mark))
                return Show(ids: IDs(imdb: mark.title.imdbID), seasons: [Season(number: episode.season, episodes: [part])])
            }
        }
    }

    private static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        // Saniyenin kesirleri her yanıtta bulunmaz.
        return try? Date(String(text.prefix(19)) + "Z", strategy: .iso8601)
    }

    private func headers(_ tokens: TraktTokens?) -> [String: String] {
        var headers = [
            "Content-Type": "application/json", "User-Agent": "OlcStream/1.0", "trakt-api-version": "2", "trakt-api-key": clientID,
        ]
        if let tokens { headers["Authorization"] = "Bearer \(tokens.access)" }
        return headers
    }

    private func get(_ path: String, _ tokens: TraktTokens) async throws -> Data {
        guard let url = URL(string: Self.api + path) else { throw SourceError.invalidAddress }
        return try await http.data(for: HTTPRequest(url: url, headers: headers(tokens)))
    }

    private func post(_ path: String, _ body: some Encodable, _ tokens: TraktTokens) async throws -> Data {
        guard let url = URL(string: Self.api + path) else { throw SourceError.invalidAddress }
        let data = try JSONEncoder().encode(body)
        return try await http.data(for: HTTPRequest(url: url, method: "POST", headers: headers(tokens), body: data))
    }

    private func send(_ address: String, body: [String: String]) async throws -> Data {
        guard let url = URL(string: address) else { throw SourceError.invalidAddress }
        let data = try JSONEncoder().encode(body)
        return try await http.data(for: HTTPRequest(url: url, method: "POST", headers: headers(nil), body: data))
    }

    private func decode<Value: Decodable>(_ data: Data) throws -> Value {
        guard let value = try? JSONDecoder().decode(Value.self, from: data) else { throw SourceError.unexpectedResponse }
        return value
    }

    private func tokens(from data: Data) throws -> TraktTokens {
        struct Answer: Decodable {
            let access_token: String
            let refresh_token: String
            let expires_in: Int
        }
        let answer: Answer = try decode(data)
        return TraktTokens(
            access: answer.access_token, refresh: answer.refresh_token, expires: .now.addingTimeInterval(Double(answer.expires_in)))
    }
}
