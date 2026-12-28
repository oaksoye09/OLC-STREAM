import Foundation
import Testing

@testable import StreamCore

/// Çalışan bir eklentiye karşı dener. Yalnızca `ADDON_TEST_URL` verilince çalışır.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["ADDON_TEST_URL"] != nil))
struct LiveAddonTests {
    @Test func readsAndPlaysFromRunningAddon() async throws {
        let address = try #require(ProcessInfo.processInfo.environment["ADDON_TEST_URL"])
        let url = try #require(AddonClient.manifestURL(from: address))
        let client = try await AddonClient.connect(url, http: URLSessionFetcher())
        let movies = try await client.catalog(for: .movie).sections.flatMap(\.items)
        print("Film: \(movies.count)")
        let movie = try #require(movies.first?.addonID)
        print("Bölümler: \(try await client.catalog(for: .movie).sections.map(\.category.name))")
        print("Kimlik: \(try await client.title(kind: .movie, id: movie))")
        guard client.hasStreams else { return }
        print("Yayın: \(try await client.streams(kind: .movie, id: movie))")

        let series = try #require(try await client.catalog(for: .series).sections.first?.items.first?.addonID)
        let episode = try #require(try await client.seriesDetails(id: series).seasons.first?.episodes.first?.addonID)
        print("Bölüm yayını: \(try await client.streams(kind: .series, id: episode))")
    }
}
