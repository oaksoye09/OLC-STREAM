import Foundation
import Testing

@testable import StreamCore

/// Sorgusuyla birlikte beklenen adresleri yanıtlar.
private struct ShelfServer: HTTPFetching {
    let answers: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        guard let answer = answers.first(where: { request.url.absoluteString.contains($0.key) })?.value else {
            throw SourceError.httpStatus(404)
        }
        return Data(answer.utf8)
    }
}

@Suite struct TitleShelfTests {
    @Test func hidesShelvesThatNeedAKey() {
        let free = TitleShelf.all(hasTMDBKey: false, year: 2026)
        #expect(!free.contains { if case .topic = $0.content { true } else { $0.content == .turkish } })
        let full = TitleShelf.all(hasTMDBKey: true, year: 2026)
        #expect(full.contains { $0.title == "Zombi" } && full.contains { $0.title == "Yerli diziler" })
        #expect(Set(full.map(\.id)).count == full.count)
    }

    @Test func readsKeylessGenrePages() async throws {
        let server = ShelfServer(answers: [
            "/catalog/movie/top/genre=Horror&skip=50.json": #"{"metas":[{"id":"tt9","name":"Korkunç","releaseInfo":"2020"}]}"#
        ])
        let catalog = TitleCatalog(http: server, tmdbKey: " ")
        let shelf = try #require(TitleShelf.all(hasTMDBKey: false, year: 2026).first { $0.content == .genre(.horror) })
        #expect(try await catalog.titles(of: shelf, page: 1).map(\.id) == ["tt9"])
    }

    @Test func readsTurkishTopicAndKeepsIMDbRating() async throws {
        let server = ShelfServer(answers: [
            "/search/keyword?": #"{"results":[{"id":1,"name":"zombie apocalypse"},{"id":2,"name":"zombie"}]}"#,
            "with_keywords=2": #"{"results":[{"id":70,"title":"Zombi Ekspresi","release_date":"2016-07-20","poster_path":"/a.jpg","overview":"Tren."}]}"#,
            "/movie/70/external_ids": #"{"imdb_id":"tt5700672"}"#,
            "/meta/movie/tt5700672.json": #"{"meta":{"id":"tt5700672","name":"Train to Busan","imdbRating":"7.6","moviedb_id":70}}"#,
        ])
        let catalog = TitleCatalog(http: server, tmdbKey: "anahtar")
        let shelf = try #require(TitleShelf.all(hasTMDBKey: true, year: 2026).first { $0.title == "Zombi" })
        let title = try #require(try await catalog.titles(of: shelf).first)
        #expect(title.name == "Zombi Ekspresi" && title.year == 2016 && title.rating == nil)
        let full = try await catalog.complete(title)
        #expect(full.name == "Zombi Ekspresi" && full.rating == 7.6 && full.id == "tt5700672")
    }

    @Test func plotTurnsTurkishAndTheRatingStays() async throws {
        let server = ShelfServer(answers: [
            "/tv/87108": #"{"id":87108,"name":"Çernobil","overview":"Santralde patlama."}"#,
            "/meta/series/tt7366338.json": #"{"meta":{"id":"tt7366338","name":"Chernobyl","imdbRating":"9.3","moviedb_id":87108,"description":"In April 1986"}}"#,
        ])
        let catalog = TitleCatalog(http: server, tmdbKey: "anahtar")
        let info = try await catalog.guide.info("tt7366338", kind: .series)
        let turkish = await catalog.inTurkish(info)
        #expect(turkish.plot == "Santralde patlama." && turkish.rating == 9.3 && turkish.name == "Chernobyl")
        #expect(await TitleCatalog(http: server, tmdbKey: "").inTurkish(info) == info)
    }

    @Test func matchesOwnFilmsByEitherName() {
        let items = ["TR | Zombi Ekspresi (2016) 1080p", "Train to Busan", "Zombi Ekspresi 2 (2020)", "Zombi Ekspresi (1990)"]
            .enumerated().map { MediaItem(id: "\($0.offset)", kind: .movie, name: $0.element, categoryID: "1") }
        let catalog = Catalog(categories: [MediaCategory(id: "1", name: "Film")], items: items)
        let title = TitleInfo(
            id: "tt1", kind: .movie, name: "Zombi Ekspresi", year: 2016, posterURL: nil, backgroundURL: nil, logoURL: nil,
            rating: nil, plot: nil, genres: [], cast: [], runtime: nil, tmdbID: nil, trailerID: nil,
            originalName: "Train to Busan")
        #expect(catalog.items(matching: title).map(\.id) == ["0", "1"])
    }

    @Test func readsEpisodeDays() async throws {
        let server = ShelfServer(answers: [
            "/meta/series/tt2.json": #"{"meta":{"id":"tt2","videos":[{"season":1,"episode":2,"name":"İki","released":"2026-12-30T21:00:00.000Z"},{"season":0,"episode":1,"released":"2026-01-01"},{"season":1,"episode":3}]}}"#
        ])
        let dates = try await TitleGuide(http: server).episodeDates(of: "tt2")
        #expect(dates == [EpisodeDate(season: 1, number: 2, name: "İki", day: "2026-12-30")])
    }
}
