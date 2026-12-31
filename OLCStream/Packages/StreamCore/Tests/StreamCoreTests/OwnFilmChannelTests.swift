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

    @Test func oyuncuKanalıHerHesaptaAyrıSatırda() throws {
        let catalog = Catalog(merging: [
            account(paris, category: "OYUNCULAR", channels: ["TR: Brad Pitt", "TR: Arnold Schwarzenegger"]),
            account(ev, category: "TR | Oyuncular", channels: ["HD: ARNOLD SCHWARZENEGGER", "FHD: ARNOLD SCHWARZENEGGER"]),
        ])
        let items = try #require(catalog.sections.first).items
        #expect(items.map(\.sourceID) == [paris, paris, ev])
        // Aynı hesabın iki kalitesi aynı filmi oynatır, birleşik kalır.
        #expect(catalog.variants(of: items[0]).count == 1)
        #expect(catalog.variants(of: items[2]).count == 2)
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

    @Test func kaliteAyrıYazılıncaDaBirleşir() {
        let names = ["Sinema tv 1080 p", "Sinema HD TV", "Sinema TV Full HD", "TR: SİNEMA TV H.265", "Sinema TV 1080i", "SINEMA TV Ultra HD"]
        #expect(Set(names.map(\.channelKey)) == ["sinematv"])
        #expect(Set(["Sinema TV 2 1080 p", "Sinema TV 2 HD"].map(\.channelKey)) == ["sinematv2"])
        #expect("Kanal P".channelKey == "kanalp")
        let accounts = [account(paris, category: "Sinema", channels: [names[0]]), account(ev, category: "Sinema", channels: [names[1]])]
        #expect(Catalog(merging: accounts).sections.flatMap(\.items).count == 1)
        #expect(StreamQuality(name: "Sinema TV Full HD") == .fullHD)
    }

    @Test func yediYirmiDört() {
        #expect(["7/24 Filmler", "24/7 Friends", "Kemal Sunal 7-24"].allSatisfy(OwnFilmChannel.isAllDay))
        #expect(!["Kanal 7", "Kanal 24", "Haber 17/24", "TV 247"].contains(where: OwnFilmChannel.isAllDay))
    }

    @Test func onlyRealBroadcastersMergeInFilmCategories() {
        #expect(["Müjde Ar", "Perihan Savaş HD", "TR: Komedi", "Aksiyon 1", "IMDB Top 250"].allSatisfy(LiveGroup.isMadeByProvider))
        #expect(
            !["Sinema TV Aksiyon", "beIN Movies Premiere", "TR: Movie Smart Türk", "Warner TV", "FX", "Dizi Smart Max", "Epic Drama", "Blu TV"]
                .contains(where: LiveGroup.isMadeByProvider))
        let (one, two) = (UUID(), UUID())
        let names = ["Müjde Ar", "Warner TV", "HD: JOHN WICK"]
        let accounts = [one, two].map {
            account($0, category: "Sinema", channels: names)
        }
        let merged = Catalog(merging: accounts, films: ["John Wick".titleKey])
        let shown = merged.liveSections.first { $0.group == .movies }?.channels.map(\.name) ?? []
        #expect(shown.filter { $0 == "Müjde Ar" }.count == 2)
        #expect(shown.filter { $0 == "Warner TV" }.count == 1)
        #expect(shown.filter { $0 == "HD: JOHN WICK" }.count == 2)
        // Kategorisinin adı bir şey söylemese de.
        let unnamed = Catalog(merging: [one, two].map { account($0, category: "TR Premium", channels: ["John Wick", "TRT 1"]) }, films: ["John Wick".titleKey])
        #expect(unnamed.sections.flatMap(\.items).count == 3)
    }

    @Test func mixesFilmChannelsButKeepsSameNamesTogether() throws {
        let names = (1...4).map { "7/24 Adile Naşit \($0)" } + (0..<30).map { "Film adı \(String(UnicodeScalar(UInt8(97 + $0 % 26))))\($0)x" }
        let items = names.map { MediaItem(id: $0, kind: .live, name: $0, categoryID: "f") }
        let mixed = items.mixedByName(seed: 7)
        #expect(mixed == items.mixedByName(seed: 7))
        #expect(mixed != items.mixedByName(seed: 8))
        #expect(Set(mixed) == Set(items) && mixed.count == items.count)
        let first = try #require(mixed.firstIndex { $0.name.contains("Adile") })
        #expect(mixed[first..<(first + 4)].map(\.name) == Array(names.prefix(4)))
    }

    @Test func cinemaComesFirstThenActorsThenSeries() throws {
        let names = [
            "7/24 Adile Naşit", "Kurtlar Vadisi", "TR: Güzel Köylü", "Babam ve Oğlum", "Dizi Smart Max", "Kemal Sunal", "Sinema TV", "Warner TV",
            "Hababam Sınıfı",
        ]
        let catalog = Catalog(
            merging: [account(paris, category: "Sinema", channels: names)], films: ["Babam ve Oğlum".titleKey, "Güzel Köylü".titleKey],
            series: ["Güzel Köylü".titleKey])
        let films = try #require(catalog.liveSections.first { $0.group == .movies })
        #expect(films.parts.map { Set($0.map(\.name)) } == [
            ["Sinema TV", "Warner TV"], ["Babam ve Oğlum", "Hababam Sınıfı"], ["7/24 Adile Naşit", "Kemal Sunal"],
            ["Kurtlar Vadisi", "TR: Güzel Köylü", "Dizi Smart Max"],
        ])
        #expect(films.channels == films.parts.flatMap { $0 })
    }

    @Test func beinChannelsLeadSports() throws {
        let names = ["A Spor", "beIN MAX 1", "TR: beIN SPORTS 2 HD", "S Sport", "B**n Sp*rts 1 FHD", "beIN Sports Haber", "TRT Spor", "beINSPORTS 3"]
        let catalog = Catalog(merging: [account(paris, category: "TR: Spor", channels: names)])
        let sport = try #require(catalog.liveSections.first { $0.group == .sport }).channels.map(\.name)
        #expect(sport == ["TR: beIN SPORTS 2 HD", "B**n Sp*rts 1 FHD", "beINSPORTS 3", "beIN MAX 1", "beIN Sports Haber", "A Spor", "S Sport", "TRT Spor"])
    }

    /// Hesap "Tabii Çocuk"u spora koyduysa orada kalır.
    @Test func channelsStayWhereTheAccountPutThem() {
        let names = ["TR: TABII SPOR 3 HD", "TR: Tabii Çocuk", "TR: Tabii Spor 1", "Discovery"]
        let sections = Catalog(merging: [account(paris, category: "TR: Spor", channels: names)]).liveSections
        #expect(sections.map(\.group) == [.sport])
        #expect(sections.first?.channels.map(\.name) == names)
    }

    /// Listede önde duran hesap hem kanalın yerini hem sırasını belirler.
    @Test func firstAccountDecidesPlaceAndOrder() throws {
        let first = account(paris, category: "TR: Ulusal", channels: ["TR: Now TV", "TR: NTV", "SD: Kanal D", "TR: ATV"])
        let second = account(ev, category: "Haber", channels: ["Halk TV", "NTV HD"])
        let third = account(UUID(), category: "Ulusal", channels: ["Beyaz TV", "ATV HD", "Kanal D HD", "NOW ʜᴅ 1080", "Halk TV"])
        func shown(_ group: LiveGroup, _ accounts: [(sourceID: UUID, catalog: Catalog)]) -> [String]? {
            Catalog(merging: accounts).liveSections.first { $0.group == group }?.channels.compactMap(\.name.channelKey)
        }
        #expect(shown(.national, [first, second, third]) == ["now", "ntv", "kanald", "atv", "beyaztv"])
        #expect(shown(.news, [first, second, third]) == ["halktv"])
        #expect(shown(.national, [second, third, first]) == ["beyaztv", "atv", "kanald", "now"])
        #expect(shown(.news, [second, third, first]) == ["halktv", "ntv"])
    }

    @Test func beinSportsStayFirstInSports() {
        let names = ["TR: Tivibu Spor", "TR: beIN Sports 2", "TR: beIN Sports Haber", "TR: beIN Sports 1", "TR: A Spor"]
        let sport = Catalog(merging: [account(paris, category: "Spor", channels: names)]).liveSections.first { $0.group == .sport }
        #expect(sport?.channels.map(\.name) == ["TR: beIN Sports 2", "TR: beIN Sports 1", "TR: beIN Sports Haber", "TR: Tivibu Spor", "TR: A Spor"])
    }

    /// Hesapta olmayan "Diğer" kategorisi uydurulmaz, tanınmayan kategori kendi adıyla durur.
    @Test func unknownCategoriesKeepTheirSharedName() throws {
        let catalog = Catalog(merging: [
            account(paris, category: "TR: OLİMPİYAT", channels: ["Tabii Spor 1", "Tabii Çocuk"]),
            account(ev, category: "OLİMPİYAT KANALLARI 4K", channels: ["TABII SPOR 1 HD", "Tabii Spor 2"]),
            account(UUID(), category: "4K", channels: ["TRT 1"]),
            account(UUID(), category: "Ulusal", channels: ["TRT 1", "ATV"]),
        ])
        #expect(catalog.liveSections.map(\.title) == ["Ulusal", "OLİMPİYAT", "4K"])
        #expect(Set(catalog.liveSections.map(\.id)).count == 3)
        #expect(catalog.liveSections[0].channels.map(\.name) == ["TRT 1", "ATV"])
        #expect(catalog.liveSections[1].channels.map(\.name) == ["Tabii Spor 1", "Tabii Çocuk", "Tabii Spor 2"])
        #expect(catalog.channels(in: .sport).map(\.name) == ["Tabii Spor 1", "Tabii Spor 2"])
    }

    @Test func beinOfTheFirstAccountComesFirst() {
        let sport = Catalog(merging: [
            account(paris, category: "Spor", channels: ["S Sport", "HD: beIN Sports 1", "HD: beIN Sports 2"]),
            account(ev, category: "Spor", channels: ["HEVC: beIN Sport 1", "TR: beIN Sports 4K | RAW", "beIN Sports 3"]),
        ]).liveSections.first
        #expect(sport?.channels.map(\.name) == ["HD: beIN Sports 1", "HD: beIN Sports 2", "beIN Sports 3", "TR: beIN Sports 4K | RAW", "S Sport"])
    }
}
