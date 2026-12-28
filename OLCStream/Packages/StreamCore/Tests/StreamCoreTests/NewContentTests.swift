import Testing

@testable import StreamCore

struct NewContentTests {
    private func movie(_ name: String, _ category: String, added: Int) -> MediaItem {
        MediaItem(id: name, kind: .movie, name: name, categoryID: category, addedAt: added)
    }

    private func wish(_ name: String, year: Int) -> TitleInfo {
        TitleInfo(
            id: "tt1", kind: .movie, name: name, year: year, posterURL: nil, backgroundURL: nil, logoURL: nil,
            rating: nil, plot: nil, genres: [], cast: [], runtime: nil, tmdbID: nil, trailerID: nil, originalName: nil)
    }

    @Test func findsArrivalsAndNewGenreItems() {
        let catalog = Catalog(
            categories: [MediaCategory(id: "k", name: "Korku / Gerilim"), MediaCategory(id: "d", name: "Dram")],
            items: [
                movie("Eski", "k", added: 5), movie("Yeni", "k", added: 20), movie("Ruh (2020)", "k", added: 30),
                movie("Ev", "d", added: 40),
            ])
        let wishes = [wish("Ruh", year: 2020), wish("Yok", year: 2021)]
        let new = NewContent(in: catalog, wishes: wishes, genres: [.horror, .thriller], after: 10)
        #expect(new.arrivals.map(\.item.id) == ["Ruh (2020)"])
        #expect(new.additions.map(\.genre) == [.horror])
        #expect(new.additions.first?.items.map(\.id) == ["Ruh (2020)", "Yeni"])
        #expect(new.newestDate == 40)

        let first = NewContent(in: catalog, wishes: [], genres: [.horror], after: nil)
        #expect(first.additions.isEmpty)
        #expect(first.newestDate == 40)
    }
}
