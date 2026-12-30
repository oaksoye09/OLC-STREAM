import Foundation
import Testing

@testable import StreamCore

@Suite struct OwnFilmChannelTests {
    private let paris = UUID()
    private let ev = UUID()

    private func account(_ id: UUID, category: String, channels: [String]) -> (sourceID: UUID, catalog: Catalog) {
        let items = channels.enumerated().map {
            MediaItem(id: "\($0)", kind: .live, name: $1, categoryID: "k", remoteID: $0)
        }
        return (id, Catalog(categories: [MediaCategory(id: "k", name: category)], items: items))
    }

    @Test func oyuncuKanalıHerHesaptaAyrıSatırdaAltAlta() throws {
        let catalog = Catalog(merging: [
            account(paris, category: "OYUNCULAR", channels: ["TR: Brad Pitt", "TR: Arnold Schwarzenegger"]),
            account(ev, category: "TR | Oyuncular", channels: ["HD: ARNOLD SCHWARZENEGGER", "FHD: ARNOLD SCHWARZENEGGER"]),
        ])
        let items = try #require(catalog.sections.first).items
        #expect(items.map(\.sourceID) == [paris, ev, paris])
        #expect(items.map(\.name.localizedLowercase).prefix(2).allSatisfy { $0.contains("arnold") })
        // Aynı hesabın iki kalitesi aynı filmi oynatır, birleşik kalır.
        #expect(catalog.variants(of: items[0]).count == 1)
        #expect(catalog.variants(of: items[1]).count == 2)
    }

    @Test func oyuncuKanalıBaşkaKategorideDeBirleşmez() {
        let catalog = Catalog(merging: [
            account(paris, category: "Oyuncular", channels: ["Jackie Chan"]),
            account(ev, category: "Sinema", channels: ["JACKIE CHAN HD"]),
        ])
        #expect(catalog.sections.flatMap(\.items).allSatisfy { catalog.variants(of: $0).count == 1 })
    }

    /// Hiçbir hesap "Oyuncular" kategorisi vermese de kanalın adı yeter.
    @Test func oyuncuAdıYeterlidir() throws {
        let catalog = Catalog(merging: [
            account(paris, category: "TR ⚡ Premium Seriler", channels: ["TR: Kemal Sunal", "TR: Vizontele", "Sinema TV"]),
            account(ev, category: "Sinema", channels: ["KEMAL SUNAL HD", "VİZONTELE", "SİNEMA TV HD"]),
        ])
        let films = try #require(catalog.liveSections.first { $0.group == .movies }).channels
        #expect(films.map(\.sourceID).count == 5)
        #expect(films.filter { $0.name.searchKey.contains("kemal sunal") }.map(\.sourceID) == [paris, ev])
    }

    @Test func normalKanalBirleşikKalır() {
        let catalog = Catalog(merging: [
            account(paris, category: "Ulusal", channels: ["TRT 1"]), account(ev, category: "Ulusal", channels: ["TRT 1 HD"]),
        ])
        #expect(catalog.sections.flatMap(\.items).count == 1)
    }

    @Test func yediYirmiDört() {
        #expect(["7/24 Filmler", "24/7 Friends", "Kemal Sunal 7-24"].allSatisfy(OwnFilmChannel.isAllDay))
        #expect(!["Kanal 7", "Kanal 24", "Haber 17/24", "TV 247"].contains(where: OwnFilmChannel.isAllDay))
    }
}
