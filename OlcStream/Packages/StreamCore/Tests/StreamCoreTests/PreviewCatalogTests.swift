import Foundation
import Testing

@testable import StreamCore

struct PreviewCatalogTests {
    private let account = UUID(), other = UUID()

    private func films(_ count: Int) -> Catalog {
        Catalog(
            categories: [MediaCategory(id: "1", name: "TR | Aksiyon"), MediaCategory(id: "2", name: "NETFLIX")],
            items: (0..<count).map {
                MediaItem(id: "\($0)", kind: .movie, name: "Film \($0)", categoryID: $0 % 2 == 0 ? "1" : "2", addedAt: $0)
            })
    }

    @Test func previewKeepsCategoriesAndNewest() throws {
        let full = Catalog(merging: [(account, films(400)), (other, films(10))])
        let data = try JSONEncoder().encode(full.preview())
        let preview = Catalog(try JSONDecoder().decode(Catalog.Snapshot.self, from: data))
        #expect(preview.sections.map(\.id) == full.sections.map(\.id))
        #expect(preview.newest.prefix(12).map(\.id) == full.newest.prefix(12).map(\.id))
        #expect(preview.platforms.map(\.platform) == full.platforms.map(\.platform))
        #expect(preview.sections.flatMap(\.items).count < 100)
    }

    @Test func removedAccountsAndHiddenCategoriesLeavePreview() throws {
        let full = Catalog(merging: [(account, films(20)), (other, films(30))])
        let hidden = try #require(full.sections.first).id
        let left = Catalog(full.preview().filtered(sources: [other], hiding: [hidden]))
        #expect(!left.isEmpty)
        #expect(left.sections.allSatisfy { $0.id != hidden && $0.items.allSatisfy { $0.sourceID == other } })
        let skipped = Catalog(full.preview(skipping: [other]))
        #expect(skipped.sections.flatMap(\.items).allSatisfy { $0.sourceID == account })
    }

    /// Hesap listesi yalnızca kategorileriyle okununca birleşik liste değişmez.
    @Test func sectionsAreEnoughForMerging() {
        let full = films(50)
        let short = Catalog(full.snapshot, onlySections: true)
        let first = Catalog(merging: [(account, full)]), second = Catalog(merging: [(account, short)])
        #expect(first.sections.map { $0.items.map(\.id) } == second.sections.map { $0.items.map(\.id) })
        #expect(first.newest == second.newest)
        #expect(first.search("Film 7").map(\.id) == second.search("Film 7").map(\.id))
    }

    /// Seri satırı açılışta hazır olsun diye serinin bütün filmleri kısa listede de bulunur.
    @Test func keepsWholeFilmSeries() {
        let others = (0..<30).map { MediaItem(id: "o\($0)", sourceID: account, kind: .movie, name: "Başka film adı \($0)x", categoryID: "1") }
        let parts = (1...3).map { MediaItem(id: "r\($0)", sourceID: account, kind: .movie, name: "Recep İvedik \($0)", categoryID: "1") }
        let full = Catalog(categories: [MediaCategory(id: "1", name: "Film")], items: others + parts)
        let short = Catalog(full.preview(perCategory: 2, series: FilmSeries.all(in: full)))
        #expect(FilmSeries.all(in: short).first?.films.map(\.id) == ["r1", "r2", "r3"])
    }
}
