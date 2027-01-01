import Foundation
import Testing

@testable import StreamCore

struct SmartListTests {
    private func film(_ name: String, _ rating: Double? = nil, genres: [Genre] = [], added: Int? = nil) -> MediaItem {
        MediaItem(id: name, kind: .movie, name: name, categoryID: "a", genres: genres, addedAt: added, rating: rating)
    }

    private func names(_ list: SmartList, _ items: [MediaItem]) -> [String] {
        list.items(in: Catalog(categories: [MediaCategory(id: "a", name: "Filmler")], items: items), now: Date(timeIntervalSince1970: 1_000_000))
            .map(\.name)
    }

    @Test func kurallaraUyanlarKalir() {
        let items = [
            film("Bir (2020)", 8.2, genres: [.drama], added: 990_000), film("İki (1999) 4K", 9, genres: [.comedy], added: 10),
            film("Üç", nil), film("Dört (2021)", 5, genres: [.drama], added: 995_000),
        ]
        var list = SmartList(name: "Deneme", kind: .movie)
        list.minimumRating = 8
        list.order = .rating
        #expect(names(list, items) == ["İki (1999) 4K", "Bir (2020)"])
        list.genres = [.drama]
        #expect(names(list, items) == ["Bir (2020)"])
        list = SmartList(name: "Yıl", kind: .movie)
        list.firstYear = 2000
        #expect(Set(names(list, items)) == ["Bir (2020)", "Dört (2021)"])
        list = SmartList(name: "Yeni", kind: .movie)
        list.addedWithinDays = 1
        #expect(names(list, items) == ["Dört (2021)", "Bir (2020)"])
        list = SmartList(name: "4K", kind: .movie)
        list.onlyUltraHD = true
        #expect(names(list, items) == ["İki (1999) 4K"])
    }

    @Test func istenmeyenSozlerSilinir() {
        #expect("TR | Film Adı (Dublaj) HD".removingWords(["TR", "dublaj", "HD"]) == "Film Adı")
        #expect("HDR Günleri".removingWords(["HD"]) == "HDR Günleri")
        #expect("Yerli".removingWords(["yerli"]) == "Yerli")
        #expect("A Yerli B Yerli C".removingWords(["Yerli"]) == "A B C")
    }

    @Test func puanSaklanir() throws {
        let item = film("Bir", 7.5)
        #expect(try JSONDecoder().decode(MediaItem.self, from: JSONEncoder().encode(item)).rating == 7.5)
    }
}
