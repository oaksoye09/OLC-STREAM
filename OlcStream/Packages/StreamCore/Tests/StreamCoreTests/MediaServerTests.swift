import Foundation
import Testing

@testable import StreamCore

/// Adresin yoluna göre hazır yanıt verir, gelen istekleri saklar.
private actor FakeServer: HTTPFetching {
    let responses: [String: String]
    private(set) var requests: [HTTPRequest] = []

    init(_ responses: [String: String]) { self.responses = responses }

    func data(for request: HTTPRequest) async throws -> Data {
        requests.append(request)
        guard let body = responses[request.url.path] else { throw SourceError.httpStatus(404) }
        return Data(body.utf8)
    }
}

@Suite struct MediaServerTests {
    private let server = URL(string: "http://ev.test:8096")!
    private var access: MediaServerAccess { MediaServerAccess(server: server, userID: "u1", token: "anahtar", deviceID: "cihaz") }

    @Test func signsIn() async throws {
        let http = FakeServer(["/Users/AuthenticateByName": #"{"User":{"Id":"u1","Name":"a"},"AccessToken":"anahtar"}"#])
        let found = try await MediaServerClient.signIn(server: server, username: "a", password: "b", deviceID: "cihaz", http: http)
        #expect(found == access)
        let request = try #require(await http.requests.first)
        #expect(request.method == "POST")
        #expect(request.headers["Authorization"]?.contains(#"DeviceId="cihaz""#) == true)
    }

    @Test func readsAddresses() {
        #expect(MediaServerClient.address(" ev.test:8096/ ")?.absoluteString == "http://ev.test:8096")
        #expect(MediaServerClient.address("https://ev.test/jellyfin/")?.absoluteString == "https://ev.test/jellyfin")
        #expect(MediaServerClient.address("  ") == nil)
    }

    @Test func listsMoviesAndPlaysThem() async throws {
        let http = FakeServer([
            "/Users/u1/Views": #"{"Items":[{"Id":"k1","Name":"Filmler","CollectionType":"movies"},{"Id":"k2","Name":"Diziler","CollectionType":"tvshows"}]}"#,
            "/Items": #"""
                {"Items":[{"Id":"f1","Name":"Film","Genres":["Comedy"],"DateCreated":"2026-01-02T03:04:05.1234567Z","RunTimeTicks":54000000000,
                "MediaSources":[{"Id":"m1","Container":"mkv","Size":7000}]}],"TotalRecordCount":1}
                """#,
        ])
        let client = MediaServerClient(access: access, http: http)
        let catalog = try await client.catalog(for: .movie)
        #expect(catalog.sections.map(\.category.name) == ["Filmler"])
        let film = try #require(catalog.sections.first?.items.first)
        #expect(film.addonID == "f1")
        #expect(film.addedAt == 1_767_323_045)
        #expect(try await client.movieDetails(id: "f1").duration == "90 dk")
        let streams = try await client.streams(id: "f1")
        #expect(streams.map(\.url.path) == ["/Videos/f1/stream.mkv", "/Videos/f1/master.m3u8"])
        #expect(PlaybackSupport.needsEmbeddedPlayer(streams[0].url))
        let file = try await client.file(id: "f1")
        #expect(file.request.url.absoluteString == "http://ev.test:8096/Items/f1/Download")
        #expect(file.request.headers["X-Emby-Token"] == "anahtar")
        #expect(file.fileExtension == "mkv")
        #expect(file.size == 7000)
    }

    @Test func listsEpisodesAndSkips() async throws {
        let http = FakeServer([
            "/Items": #"{"Items":[{"Id":"d1","Name":"Dizi"}]}"#,
            "/Shows/d1/Episodes": #"{"Items":[{"Id":"b1","Name":"Bir","IndexNumber":1,"ParentIndexNumber":1},{"Id":"b2","Name":"İki","IndexNumber":1,"ParentIndexNumber":2}]}"#,
            "/MediaSegments/b1": #"{"Items":[{"Type":"Intro","StartTicks":100000000,"EndTicks":900000000},{"Type":"Commercial","StartTicks":0,"EndTicks":1}]}"#,
        ])
        let client = MediaServerClient(access: access, http: http)
        let details = try await client.seriesDetails(id: "d1")
        #expect(details.seasons.map(\.number) == [1, 2])
        let last = try #require(details.seasons.last?.episodes.first)
        #expect(details.episodes(before: last).map(\.addonID) == ["b1"])
        #expect(await client.skips(id: "b1") == [SkipSpan(kind: .intro, start: 10, end: 90)])
        #expect(await client.skips(id: "b2").isEmpty)
    }
}
