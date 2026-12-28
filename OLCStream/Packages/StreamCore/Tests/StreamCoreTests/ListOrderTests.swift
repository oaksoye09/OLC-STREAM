import Foundation
import Testing

@testable import StreamCore

@Suite struct NewestTests {
    @Test func newestComesFirstAndUndatedOnesAreLeftOut() {
        let items = [("A", 10), ("B", nil), ("C", 30), ("D", 10), ("E", 0)].map { name, added in
            MediaItem(id: name, kind: .movie, name: name, categoryID: "1", addedAt: added)
        }
        let catalog = Catalog(categories: [MediaCategory(id: "1", name: "Film")], items: items)
        #expect(catalog.newest.map(\.name) == ["C", "A", "D"])
        let merged = Catalog(merging: [(UUID(), Catalog(catalog.snapshot))])
        #expect(merged.newest.map(\.name) == ["C", "A", "D"])
    }

    /// Sunucu aynı filmi birkaç kategoride verince ızgarada aynı kimlik yineleniyor ve afişlerin yeri boş kalıyordu.
    @Test func filmInSeveralCategoriesIsListedOnce() {
        func film(_ id: Int, _ name: String, in category: String, added: Int) -> MediaItem {
            MediaItem(id: "movie-\(id)", kind: .movie, name: name, categoryID: category, addedAt: added)
        }
        let categories = [
            MediaCategory(id: "1", name: "Dram"), MediaCategory(id: "2", name: "Dram 2024"),
            MediaCategory(id: "3", name: "IMDb 250"),
        ]
        let first = Catalog(
            categories: categories,
            items: [
                film(1, "Dangal", in: "1", added: 30), film(1, "Dangal", in: "2", added: 30),
                film(1, "Dangal", in: "3", added: 30), film(1, "Dangal", in: "3", added: 30),
                film(2, "Banker", in: "1", added: 20),
            ])
        let second = Catalog(categories: categories, items: [film(9, "DANGAL", in: "1", added: 25)])
        let merged = Catalog(merging: [(UUID(), first), (UUID(), second)])

        #expect(merged.newest.map(\.name) == ["Dangal", "Banker"])
        #expect(merged.sections.map(\.items.count) == [2, 1, 1])
        // İki hesaptaki aynı film tek afiştir, ikisi de seçilebilir.
        #expect(merged.genres.first { $0.genre == .drama }?.items.count == 2)
        #expect(merged.search("dangal").count == 1)
        #expect(merged.search("dangal").first.map { Set(merged.variants(of: $0).map(\.sourceID)).count } == 2)
    }
}

@Suite struct ListOrderTests {
    private let names = ["Korku", "Gerilim", "Aksiyon", "Dram"]

    @Test func withoutASavedOrderNothingMoves() {
        #expect(names.arranged(by: [], id: { $0 }) == names)
    }

    @Test func savedOrderComesFirstAndNewOnesStayLast() {
        #expect(names.arranged(by: ["Dram", "Korku"], id: { $0 }) == ["Dram", "Korku", "Gerilim", "Aksiyon"])
    }

    @Test func removedOnesAreIgnored() {
        #expect(names.arranged(by: ["Silinen", "Dram", "Dram"], id: { $0 }) == ["Dram", "Korku", "Gerilim", "Aksiyon"])
    }

    @Test func alternatesBetweenSources() {
        let (first, second) = (UUID(), UUID())
        let items = [("A", first), ("B", first), ("C", first), ("D", second)].map { name, source in
            MediaItem(id: name, sourceID: source, kind: .movie, name: name, categoryID: "1")
        }
        #expect(items.alternatingSources().map(\.name) == ["A", "D", "B", "C"])
    }
}
