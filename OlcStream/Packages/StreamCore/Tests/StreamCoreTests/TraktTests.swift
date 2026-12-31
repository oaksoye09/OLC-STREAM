import Foundation
import Testing

@testable import StreamCore

private actor FakeTrakt: HTTPFetching {
    let responses: [String: String]
    let status: Int
    private(set) var requests: [HTTPRequest] = []

    init(_ responses: [String: String], otherwise status: Int = 404) {
        self.responses = responses
        self.status = status
    }

    func data(for request: HTTPRequest) async throws -> Data {
        requests.append(request)
        guard let body = responses[request.url.path] else { throw SourceError.httpStatus(status) }
        return Data(body.utf8)
    }

    func bodies() -> [String] { requests.compactMap { $0.body.map { String(decoding: $0, as: UTF8.self) } } }
}

@Suite struct TraktTests {
    private let tokens = TraktTokens(access: "a", refresh: "r", expires: .distantFuture)
    private let code = TraktCode(
        deviceCode: "d", userCode: "ABCD1234", page: URL(string: "https://auth.trakt.tv/activate")!, interval: 5, expires: .distantFuture)

    @Test func startsSignIn() async throws {
        let http = FakeTrakt([
            "/oauth/device/code":
                #"{"device_code":"d","user_code":"ABCD1234","verification_url":"https://auth.trakt.tv/activate","expires_in":600,"interval":5}"#,
            "/oauth/device/token": #"{"access_token":"a","token_type":"bearer","expires_in":604800,"refresh_token":"r","scope":"public","created_at":1}"#,
        ])
        let client = TraktClient(clientID: "kimlik", http: http)
        let found = try await client.code()
        #expect(found.userCode == "ABCD1234")
        let tokens = try #require(try await client.tokens(for: found))
        #expect(tokens.access == "a" && tokens.refresh == "r" && !tokens.needsRefresh())
        let request = try #require(await http.requests.first)
        #expect(request.url.host == "auth.trakt.tv")
        #expect(request.headers["trakt-api-key"] == "kimlik")
    }

    @Test func waitsForApproval() async throws {
        #expect(try await TraktClient(clientID: "k", http: FakeTrakt([:], otherwise: 400)).tokens(for: code) == nil)
        await #expect(throws: TraktError.codeExpired) {
            try await TraktClient(clientID: "k", http: FakeTrakt([:], otherwise: 410)).tokens(for: code)
        }
        await #expect(throws: TraktError.denied) {
            try await TraktClient(clientID: "k", http: FakeTrakt([:], otherwise: 418)).tokens(for: code)
        }
        await #expect(throws: TraktError.unknownApp) { try await TraktClient(clientID: "k", http: FakeTrakt([:], otherwise: 403)).code() }
    }

    @Test func reportsEpisodeWithItsOwnID() async throws {
        let http = FakeTrakt(["/shows/tt1/seasons/2/episodes/3": #"{"ids":{"trakt":77}}"#, "/scrobble/stop": "{}"])
        let title = try #require(TraktTitle(imdbID: "tt1", episode: .init(season: 2, number: 3)))
        try await TraktClient(clientID: "k", http: http).report(.stop, title, percent: 95, tokens)
        let body = try #require(await http.bodies().first)
        #expect(body.contains(#""trakt":77"#) && body.contains(#""progress":95"#) && !body.contains("movie"))
        #expect(await http.requests.last?.headers["Authorization"] == "Bearer a")
    }

    @Test func repeatedReportIsNotAnError() async throws {
        let title = try #require(TraktTitle(imdbID: "tt5", episode: nil))
        try await TraktClient(clientID: "k", http: FakeTrakt([:], otherwise: 409)).report(.stop, title, percent: 95, tokens)
        #expect(TraktTitle(imdbID: "tmdb:5", episode: nil) == nil)
    }

    @Test func addsAndRemovesMarks() async throws {
        let http = FakeTrakt(["/sync/history": "{}", "/sync/history/remove": "{}"])
        let film = try #require(TraktTitle(imdbID: "tt5", episode: nil))
        let part = try #require(TraktTitle(imdbID: "tt1", episode: .init(season: 2, number: 3)))
        try await TraktClient(clientID: "k", http: http).send(
            [
                TraktMark(title: film, isWatched: true, date: Date(timeIntervalSince1970: 0)),
                TraktMark(title: part, isWatched: false, date: .now),
            ], tokens)
        #expect(await http.requests.map(\.url.path) == ["/sync/history", "/sync/history/remove"])
        let bodies = await http.bodies()
        #expect(bodies[0].contains("1970-01-01T00:00:00Z") && bodies[0].contains("tt5"))
        #expect(bodies[1].contains(#""number":3"#) && !bodies[1].contains("watched_at"))
    }

    @Test func readsWhatWasWatched() async throws {
        let http = FakeTrakt([
            "/shows/tt1/progress/watched": #"""
                {"aired":2,"completed":1,"seasons":[{"number":1,"episodes":[
                {"number":1,"completed":true,"last_watched_at":"2026-01-02T03:04:05.000Z"},{"number":2,"completed":false,"last_watched_at":null}]}]}
                """#,
            "/movies/tt5": #"{"title":"Film","ids":{"trakt":9,"imdb":"tt5"}}"#,
            "/sync/history/movies/9": #"[{"id":1,"watched_at":"2026-01-02T03:04:05.000Z","action":"watch","type":"movie"}]"#,
        ])
        let client = TraktClient(clientID: "k", http: http)
        let date = Date(timeIntervalSince1970: 1_767_323_045)
        #expect(try await client.watchedEpisodes(of: "tt1", tokens) == [.init(season: 1, number: 1): date])
        #expect(try await client.lastWatch(ofMovie: "tt5", tokens) == date)
    }
}
