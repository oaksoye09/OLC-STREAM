import Foundation
import Testing

@testable import StreamCore

@Suite struct ChannelOrderTests {
    private func merged(_ accounts: [[String]], kind: MediaKind = .live) -> Catalog {
        Catalog(merging: accounts.map { names in
            let items = names.enumerated().map {
                MediaItem(id: "\($0.offset)", kind: kind, name: $0.element, categoryID: "1")
            }
            return (UUID(), Catalog(categories: [MediaCategory(id: "1", name: "Ulusal")], items: items))
        })
    }

    private func names(_ catalog: Catalog) -> [String] {
        catalog.sections.flatMap(\.items).map(\.name)
    }

    @Test func listsSameChannelOnceInAlphabeticalOrder() throws {
        let catalog = merged([["TRT 11", "TRT 1 HD", "Çay TV", "atv", "TRT 2"], ["TR: ATV FHD", "Cem TV", "TR | TRT1 4K"]])
        #expect(names(catalog) == ["atv", "Cem TV", "Çay TV", "TRT 1 HD", "TRT 2", "TRT 11"])

        let channel = try #require(catalog.search("trt 1 hd").first)
        let variants = catalog.variants(of: channel)
        #expect(variants.map(\.name) == ["TRT 1 HD", "TR | TRT1 4K"])
        #expect(Set(variants.map(\.sourceID)).count == 2)
        // Gizlenen karşılık da kimliğiyle bulunur ve aynı kategoriye götürür.
        #expect(catalog.item(id: variants[1].id) == variants[1])
        #expect(catalog.section(containing: variants[1])?.items.contains(channel) == true)
    }

    @Test func singleAccountListsQualitiesOnce() throws {
        let catalog = merged([["Kanal D", "atv HD", "atv 4K"]])
        #expect(names(catalog) == ["atv HD", "Kanal D"])
        let channel = try #require(catalog.search("atv").first)
        #expect(catalog.variants(of: channel).map(\.quality) == [.hd, .ultraHD])
        #expect(names(merged([["Kanal D", "atv"]])) == ["atv", "Kanal D"])
    }

    /// Kalite adın başında da sonunda da yazılabilir.
    @Test(arguments: ["TR: 360 TV - QHD", "4K: 360 TV", "360 TV 4K", "UHD TR | 360 TV"])
    func qualityAnywhereInTheNameIsTheSameChannel(name: String) {
        #expect(names(merged([["360 TV"], [name]])) == ["360 TV"])
    }

    @Test func realProviderNamesShareOneRow() throws {
        let catalog = merged([
            ["SD: beIN Sports 3", "SD: beIN Sports 4"], ["beIN Sports 3 | 50 FPS"], ["beIN SPORTS 3 1080", "beIN SPORTS 4 720 (CİHAZ)"],
        ])
        #expect(names(catalog) == ["beIN Sports 3 | 50 FPS", "beIN SPORTS 4 720 (CİHAZ)"])
        let channel = try #require(catalog.search("sports 3").first)
        #expect(catalog.variants(of: channel).count == 3)
    }

    /// Bazı sağlayıcılar kaliteyi süslü harflerle yazar.
    @Test func mergesFancyQualityLetters() {
        let catalog = merged([["TR: A Spor", "ASPOR FHD (50FPS)"], ["ASPOR ʜᴅ 720", "ASPOR ᴴᴰ 1080"]])
        #expect(names(catalog).count == 1)
        #expect(StreamQuality(name: "ASPOR ʜᴅ") == .hd)
    }

    /// 4K yayınlar çoğu hesapta ayrı bir kategoridedir. Başka ülkenin aynı adlı kanalı karışmaz.
    @Test func findsQualitiesInOtherCategories() throws {
        let categories = [("1", "TR | Spor"), ("2", "4K UHD"), ("3", "FR | Sport")].map { MediaCategory(id: $0, name: $1) }
        let items = ["Spor 1 HD", "Spor 1 4K", "Spor 1 FHD"].enumerated().map {
            MediaItem(id: "\($0.offset)", kind: .live, name: $0.element, categoryID: "\($0.offset + 1)")
        }
        let catalog = Catalog(merging: [(UUID(), Catalog(categories: categories, items: items))])
        #expect(names(catalog).count == 3)
        let channel = try #require(catalog.search("spor 1 hd").first)
        #expect(catalog.variants(of: channel).map(\.name) == ["Spor 1 HD", "Spor 1 4K"])
    }

    @Test(arguments: [
        ("TRT 4K", StreamQuality.ultraHD), ("TR: TRT 1 FHD", .fullHD), ("atv [HD]", .hd), ("Kanal 7 SD", .standard),
        ("TRT 1", nil),
    ])
    func readsQuality(name: String, quality: StreamQuality?) {
        #expect(StreamQuality(name: name) == quality)
    }

    @Test func filmsOfOneAccountKeepTheirOrder() {
        #expect(names(merged([["B", "A", "C"]], kind: .movie)) == ["B", "A", "C"])
    }

    @Test func sharedFilmsComeFirstAndAccountsAlternate() throws {
        let catalog = merged(
            [["Alfa 1", "Alfa 2", "TR | Zor Ölüm (1988) 1080p"], ["Beta 1", "Zor Ölüm - 1988", "Beta 2"], ["ZOR ÖLÜM", "Zor Ölüm (2013)"]],
            kind: .movie)
        // Yılı uzak olan başka filmdir, yılı yazmayan ise hangisi olduğu belli olmadığı için ayrı kalır.
        #expect(names(catalog) == ["TR | Zor Ölüm (1988) 1080p", "Alfa 1", "Beta 1", "ZOR ÖLÜM", "Alfa 2", "Beta 2", "Zor Ölüm (2013)"])
        let shared = try #require(catalog.sections.first?.items.first)
        #expect(catalog.variants(of: shared).map(\.name) == ["TR | Zor Ölüm (1988) 1080p", "Zor Ölüm - 1988"])
        #expect(catalog.oncePerTitle(catalog.search("zor olum")).count == 3)
    }

    @Test func undatedFilmJoinsTheOnlyMatch() {
        let catalog = merged([["Klaus (2019)"], ["Klaus"], ["Klaus - 2020"]], kind: .series)
        #expect(names(catalog) == ["Klaus (2019)"])
        #expect(catalog.variants(of: catalog.sections[0].items[0]).count == 3)
    }

    @Test func mergesLargeFilmListsQuickly() {
        let lists = (0..<2).map { account in (0..<30_000).map { "TR | Film Adı K\($0 * 2 + account * 3) (\(1950 + $0 % 70)) 1080p" } }
        let start = ContinuousClock.now
        _ = merged(lists, kind: .movie)
        let elapsed = ContinuousClock.now - start
        print("60.000 film: \(elapsed)")
        #expect(elapsed < .seconds(60))
    }

    @Test func sortsLargeListsQuickly() {
        let list = (0..<20_000).map { "Kanal K\($0 * 7919 % 20_000) HD" }
        let start = ContinuousClock.now
        #expect(names(merged([list, list])).count == 20_000)
        let elapsed = ContinuousClock.now - start
        print("40.000 kanal: \(elapsed)")
        #expect(elapsed < .seconds(20))
    }
}
