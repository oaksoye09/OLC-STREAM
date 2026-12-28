import Foundation
import Testing

@testable import StreamCore

private struct GenreServer: HTTPFetching {
    func data(for request: HTTPRequest) async throws -> Data {
        let url = request.url.absoluteString
        if url.contains("skip=") { return Data(#"{"metas":[]}"#.utf8) }
        guard url.contains("Horror") else { return Data(#"{"metas":[{"id":"tt9","name":"Outlander","releaseInfo":"2014–"}]}"#.utf8) }
        return Data(#"{"metas":[{"id":"tt1","name":"From","releaseInfo":"2022–"},{"id":"tt2","name":"Dark Shadows","releaseInfo":"1966–1971"}]}"#.utf8)
    }
}

@Suite struct SeriesGenresTests {
    @Test func fillsGenresTheAccountDoesNotSend() async throws {
        let genres = try await SeriesGenres.load(http: GenreServer())
        #expect(genres.genres(of: "TR | FROM (2022) 1080p") == [.horror])
        #expect(genres.genres(of: "From") == [.horror])
        // Aynı adlı başka yapım.
        #expect(genres.genres(of: "Dark Shadows (2012)").isEmpty)
        #expect(genres.genres(of: "Bilinmeyen").isEmpty)
        let saved = try JSONDecoder().decode(SeriesGenres.self, from: JSONEncoder().encode(genres))
        #expect(saved == genres)

        let account = UUID()
        let catalog = Catalog(
            categories: [MediaCategory(id: "k", name: "Korku Dizileri"), MediaCategory(id: "n", name: "Netflix")],
            items: [
                MediaItem(id: "1", kind: .series, name: "From (2022)", categoryID: "n", genres: [.drama]),
                MediaItem(id: "2", kind: .series, name: "Musallat", categoryID: "k", genres: [.drama]),
                MediaItem(id: "3", kind: .series, name: "Dark", categoryID: "n", genres: [.drama]),
            ])
        let merged = Catalog(merging: [(sourceID: account, catalog: catalog)], seriesGenres: genres)
        #expect(Set(merged.genres.first { $0.genre == .horror }?.items.map(\.name) ?? []) == ["From (2022)", "Musallat"])
        #expect(merged.genres.first { $0.genre == .drama }?.items.count == 3)
    }
}
