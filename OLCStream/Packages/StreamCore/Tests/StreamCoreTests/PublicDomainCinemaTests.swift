import Foundation
import Testing

@testable import StreamCore

private struct FakeArchive: HTTPFetching {
    let lists: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let category = query.first { $0.name == "category_id" }?.value ?? ""
        guard let body = lists[category] else { throw SourceError.httpStatus(500) }
        return Data(body.utf8)
    }
}

@Suite struct PublicDomainCinemaTests {
    /// 28 Aralık 2026.
    private let now = Date(timeIntervalSince1970: 1_798_459_200)
    private let films = #"""
        [{"stream_id":1,"name":"The General (1926)","year":"1926","tmdb":"961","genre":"Comedy","container_extension":"mp4","added":"5"},
         {"stream_id":2,"name":"The Seventh Seal (1957)","year":"1957","tmdb":"490"},
         {"stream_id":3,"name":"Son yıl (1930)","year":1930,"tmdb":3},
         {"stream_id":4,"name":"M (1931)","year":"1931","tmdb":"832"},
         {"stream_id":5,"name":"Yılı yanlış video (1918)","year":"1918","tmdb":""},
         {"stream_id":6,"name":"Yılsız","year":"","tmdb":"7"},
         {"name":"kimliksiz"},
         {"stream_id":237838168,"name":"His Girl Friday (1940)","year":"1940","tmdb":"3085","genre":"Comedy"}]
        """#

    @Test func keepsOnlyFilmsKnownToBeFree() async throws {
        let http = FakeArchive(lists: ["4": films, "7": "[]", "1": "[]"])
        let catalog = try await PublicDomainCinema.catalog(http: http, now: now)
        #expect(catalog.sections.map(\.category.name) == ["Telifsiz klasik filmler"])
        #expect(Set(catalog.sections[0].items.compactMap(\.remoteID)) == [1, 3, 237838168])
        #expect(catalog.genres.map(\.genre) == [.comedy])
        #expect(catalog.newest.isEmpty)
    }

    @Test func nextYearFreesOneMoreYear() async throws {
        let http = FakeArchive(lists: ["4": films, "7": "[]", "1": "[]"])
        let catalog = try await PublicDomainCinema.catalog(http: http, now: now.addingTimeInterval(7 * 86_400))
        #expect(catalog.item(id: "movie-4") != nil)
    }

    @Test func silentFilmsStayOutOfGenres() async throws {
        let http = FakeArchive(lists: ["4": "[]", "7": films, "1": "[]"])
        let catalog = try await PublicDomainCinema.catalog(http: http, now: now)
        #expect(catalog.sections.map(\.category.name) == ["Sessiz filmler"])
        #expect(catalog.genres.isEmpty)
    }

    /// Yarım liste, telefonda saklanan tam listenin yerine geçmez.
    @Test func failsWhenAnyListFails() async {
        await #expect(throws: SourceError.httpStatus(500)) {
            try await PublicDomainCinema.catalog(http: FakeArchive(lists: ["4": films, "7": "[]"]), now: now)
        }
    }

    @Test func buildsPlaybackAddress() {
        #expect(
            PublicDomainCinema.account.movieURL(id: 1, fileExtension: "mp4").absoluteString
                == "https://archivewatch-pulse.benwilkoff.workers.dev/movie/archivewatch/archivewatch/1.mp4")
    }
}
