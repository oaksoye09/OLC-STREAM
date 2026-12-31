import Foundation
import Testing

@testable import StreamCore

private struct Wikidata: HTTPFetching {
    func data(for request: HTTPRequest) async throws -> Data {
        Data(#"""
            {"results":{"bindings":[
              {"person":{"value":"Q9"},"imdb":{"value":"tt9"},"en":{"value":"Someone Else"}},
              {"person":{"value":"Q1"},"imdb":{"value":"tt1"},"tr":{"value":"Titanik"},"original":{"value":"Titanic"},"year":{"value":"1997"},"series":{"value":"0"}},
              {"person":{"value":"Q1"},"imdb":{"value":"tt2"},"tr":{"value":"Maria (film, 2024)"},"original":{"value":"Maria"},"year":{"value":"2024"}},
              {"person":{"value":"Q1"},"imdb":{"value":"tt3"},"en":{"value":"The Regime"},"series":{"value":"1"}}]}}
            """#.utf8)
    }
}

private struct Pages: HTTPFetching {
    let pages: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        let address = request.url.absoluteString
        guard let page = pages.first(where: { address.contains($0.key) }) else { throw SourceError.unexpectedResponse }
        return Data(page.value.utf8)
    }
}

@Suite struct ActorWorksTests {
    /// "Önder Selen" araması "Under the Sun" gibi benzer yazılan filmleri döndürüyordu.
    @Test func leavesOutTitlesTheActorIsNotIn() async throws {
        let http = Pages(pages: [
            "catalog/movie": #"{"metas":[{"id":"tt1","name":"Under the Sun"},{"id":"tt2","name":"Bizim Film"}]}"#,
            "catalog/series": #"{"metas":[]}"#,
            "meta/movie/tt1": #"{"meta":{"id":"tt1","name":"Under the Sun","cast":["Rolf Lassgård"]}}"#,
            "meta/movie/tt2": #"{"meta":{"id":"tt2","name":"Bizim Film","cast":["Onder Selen"]}}"#,
        ])
        #expect(try await ActorWorks(http: http).popular("Önder Selen").map(\.id) == ["tt2"])
    }

    @Test func readsWorksFromTMDB() async throws {
        let http = Pages(pages: [
            "search/person": #"{"results":[{"id":5,"name":"Önder Selenay"},{"id":7,"name":"Önder Selen"}]}"#,
            "person/7/combined_credits": #"""
                {"cast":[
                  {"id":1,"media_type":"tv","name":"Jasmine","original_name":"Jasmine","vote_count":3,"first_air_date":"2025-12-12","genre_ids":[18]},
                  {"id":1,"media_type":"movie","title":"Güneş","original_title":"The Sun","vote_count":9,"genre_ids":[]},
                  {"id":2,"media_type":"tv","name":"Sohbet","vote_count":99,"genre_ids":[10767]}]}
                """#,
        ])
        let works = try await TitleCatalog(http: http, tmdbKey: "k").works(of: "Önder Selen")
        #expect(works.map(\.name) == ["Güneş", "Jasmine"])
        #expect(works.map(\.kind) == [.movie, .series])
        #expect(works.map(\.originalName) == ["The Sun", nil])
        #expect(try await TitleCatalog(http: http, tmdbKey: "").works(of: "Önder Selen").isEmpty)
    }

    @Test func readsScenesOfAFilm() async throws {
        let http = Pages(pages: [
            "person/7/combined_credits": #"{"cast":[{"id":4,"media_type":"movie","title":"Film","backdrop_path":"/ana.jpg"}]}"#,
            "search/person": #"{"results":[{"id":7,"name":"Oyuncu"}]}"#,
            "movie/4/images": #"{"backdrops":[{"file_path":"/bir.jpg"},{"width":3},{"file_path":"/iki.jpg"}]}"#,
        ])
        let titles = TitleCatalog(http: http, tmdbKey: "k")
        let film = try #require(try await titles.works(of: "Oyuncu").first)
        #expect(await titles.scenes(of: film).map(\.lastPathComponent) == ["bir.jpg", "iki.jpg"])
        #expect(await TitleCatalog(http: http, tmdbKey: "").scenes(of: film).map(\.lastPathComponent) == ["ana.jpg"])
    }

    @Test func readsTurkishAndOriginalNames() async throws {
        let works = try await ActorWorks(http: Wikidata()).all("Kate \"Winslet")
        #expect(works.map(\.name) == ["Titanik", "Maria", "The Regime"])
        #expect(works.map(\.originalName) == ["Titanic", nil, nil])
        #expect(works.map(\.kind) == [.movie, .movie, .series])
        #expect(works[0].year == 1997)
    }

    @Test func findsWorksInAccounts() async throws {
        let works = try await ActorWorks(http: Wikidata()).all("Kate Winslet")
        func film(_ id: String, _ name: String) -> MediaItem { MediaItem(id: id, kind: .movie, name: name, categoryID: "1") }
        let catalog = Catalog(
            categories: [MediaCategory(id: "1", name: "Dram")],
            items: [film("a", "Maria (1999)"), film("b", "TR | Titanic (1997) 1080p"), film("c", "Titanik - 1997"), film("d", "Başka")])
        #expect(TitleIndex(catalog).items(for: works).map(\.item.id) == ["c"])
    }
}
