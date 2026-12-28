import Foundation
import Testing

@testable import StreamCore

/// Gerçek bir Plex sunucusuna karşı isteğe bağlı deneme:
/// `PLEX_TEST_SERVER=http://127.0.0.1:32400 swift test --filter LivePlexTests`
@Suite(.enabled(if: ProcessInfo.processInfo.environment["PLEX_TEST_SERVER"] != nil))
struct LivePlexTests {
    @Test func readsAndPlaysRealServer() async throws {
        let address = try #require(ProcessInfo.processInfo.environment["PLEX_TEST_SERVER"])
        let client = PlexClient(
            server: try #require(URL(string: address)), device: PlexDevice(), token: "", http: URLSessionFetcher())
        let movie = try #require(try await client.catalog(for: .movie).sections.first?.items.first)
        let movieID = try #require(movie.remoteID)
        _ = try await client.movieDetails(id: movieID)
        let show = try #require(try await client.catalog(for: .series).sections.first?.items.first)
        let details = try await client.seriesDetails(id: try #require(show.remoteID))
        let episode = try #require(details.seasons.first?.episodes.first)

        for id in [movieID, episode.id] {
            let url = try await client.playbackURL(id: id)
            let playlist = String(decoding: try await URLSessionFetcher().data(from: url), as: UTF8.self)
            #expect(playlist.contains("#EXT-X-STREAM-INF"))
        }
    }
}
