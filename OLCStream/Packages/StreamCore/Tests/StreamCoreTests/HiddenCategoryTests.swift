import Foundation
import Testing

@testable import StreamCore

struct HiddenCategoryTests {
    private let account = UUID()

    private var catalog: Catalog {
        Catalog(
            categories: [MediaCategory(id: "1", name: "TR | Spor"), MediaCategory(id: "2", name: "DE | Sport")],
            items: [
                MediaItem(id: "a", kind: .live, name: "Kanal A", categoryID: "1"),
                MediaItem(id: "b", kind: .live, name: "Kanal B", categoryID: "2"),
            ])
    }

    @Test func hiddenCategoryLeavesListsAndSearch() throws {
        let catalogs = [(sourceID: account, catalog: catalog)]
        let all = Catalog.categories(merging: catalogs)
        #expect(all.map(\.name) == ["TR | Spor", "DE | Sport"])
        let merged = Catalog(merging: catalogs, hiding: [try #require(all.last).id])
        #expect(merged.sections.map(\.category.name) == ["TR | Spor"])
        #expect(merged.search("Kanal").map(\.name) == ["Kanal A"])
        #expect(Set(Catalog(merging: catalogs).sections.map(\.id)) == Set(all.map(\.id)))
    }

    @Test(arguments: [
        ("DE | Sport", true), ("[FR] Cinéma", true), ("UK: News", true), ("Almanya Spor", true), ("EXYU - Film", true),
        ("TR | Spor", false), ("TV Dizileri", false), ("AT YARIŞI", false), ("TV | Dizi", false), ("4K | Film", false),
        ("Spor", false), ("BELGESEL", false), ("", false),
    ])
    func foreignNames(name: String, isForeign: Bool) {
        #expect(MediaCategory(id: "x", name: name).isForeign == isForeign)
    }
}

struct AddedContentTests {
    @Test func countsOnlyLaterTitlesOnce() {
        let account = UUID(), other = UUID()
        func catalog(_ films: [(String, Int?)]) -> Catalog {
            Catalog(
                categories: [MediaCategory(id: "1", name: "Film")],
                items: films.enumerated().map {
                    MediaItem(id: "\($0)", kind: .movie, name: $1.0, categoryID: "1", addedAt: $1.1)
                })
        }
        let merged = Catalog(merging: [
            (sourceID: account, catalog: catalog([("Eski (2001)", 10), ("Yeni (2020)", 30), ("Tarihsiz", nil)])),
            (sourceID: other, catalog: catalog([("Yeni (2020)", 25), ("Orta (2010)", 21)])),
        ])
        #expect(merged.added(after: 20).map(\.name) == ["Yeni (2020)", "Orta (2010)"])
        #expect(merged.added(after: 30).isEmpty)
    }
}
