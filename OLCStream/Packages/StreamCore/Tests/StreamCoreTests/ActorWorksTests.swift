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

@Suite struct ActorWorksTests {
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
