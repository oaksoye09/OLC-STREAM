import Foundation
import Testing

@testable import StreamCore

private struct FakeSite: HTTPFetching {
    let pages: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        guard let body = pages[request.url.absoluteString] else { throw SourceError.httpStatus(404) }
        return Data(body.utf8)
    }
}

@Suite struct SiteParserTests {
    @Test(arguments: [
        ("www.hdfilmcehennemi.nl", "https://www.hdfilmcehennemi.nl"),
        (" https://filmmodu.one/ ", "https://filmmodu.one"),
        ("http://ornek.test/a/b/", "http://ornek.test/a/b"),
    ])
    func normalizesAddress(input: String, expected: String) {
        #expect(ScraperSite.address(input)?.absoluteString == expected)
    }

    @Test func rejectsEmptyAddress() {
        #expect(ScraperSite.address("  ") == nil)
    }

    @Test(arguments: [
        ("https://www.hdfilmcehennemi.nl", "Hdfilmcehennemi"),
        ("https://filmmodu.one", "Filmmodu"),
        ("https://dizipal.net", "Dizipal"),
    ])
    func namesFromHost(address: String, expected: String) {
        #expect(ScraperSite.name(of: URL(string: address)!) == expected)
    }

    @Test func readsLinksFromHomePage() {
        let html = """
            <html><body>
            <a href="/film/aaaa-izle">Yeni <b>Film</b></a>
            <a href="https://www.hdfilmcehennemi.nl/dizi/ornek-dizi">Ornek Dizi</a>
            <a href="/film/aaaa-izle">Yeni Film</a>
            <a href="/static/logo.png">logo</a>
            <a href="https://baska.test/film/x">Baska site</a>
            </body></html>
            """
        let base = URL(string: "https://www.hdfilmcehennemi.nl")!
        let all = ScraperSite.items(fromHTML: html, base: base)
        let movies = all.filter { $0.kind == .movie }
        let series = all.filter { $0.kind == .series }
        #expect(movies.map(\.name) == ["Yeni Film"])
        #expect(series.map(\.name) == ["Ornek Dizi"])
        #expect(movies[0].addonID == "https://www.hdfilmcehennemi.nl/film/aaaa-izle")
    }

    @Test(arguments: [("filmler", true), ("diziler", true), ("film/bir", false), ("dizipal/dizi/x", false), ("hakkimizda", false)])
    func menuLinkPath(path: String, expected: Bool) {
        #expect(ScraperSite.isMenuLink("/" + path) == expected)
    }

    @Test func buildsSectionsFromCategories() async throws {
        let home = """
            <a href="/filmler">Filmler</a>
            <a href="/diziler">Diziler</a>
            <a href="/dizipal/dizi/ev-dizisi">Ev Dizisi</a>
            <a href="/film/top">Ana Sayfa Filmi</a>
            <a href="/filmler">Filmler</a>
            """
        let movies = """
            <a href="/film/bir">Bir</a>
            <a href="/film/iki">İki</a>
            <a href="/diziler">Diziler</a>
            """
        let series = """
            <a href="/dizi/uc">Üç</a>
            <a href="/filmler">Filmler</a>
            """
        let page = URL(string: "https://site.test")!
        let client = ScraperSiteClient(
            url: page,
            http: FakeSite(pages: [
                "https://site.test": home,
                "https://site.test/filmler": movies,
                "https://site.test/diziler": series,
            ]))
        let movieCatalog = try await client.catalog(for: .movie)
        #expect(movieCatalog.sections.map(\.category.name) == ["Ana sayfa", "Filmler"])
        #expect(movieCatalog.sections[0].items.map(\.name) == ["Ana Sayfa Filmi"])
        #expect(movieCatalog.sections[0].items.allSatisfy { $0.categoryID == "site" })
        #expect(movieCatalog.sections[1].items.map(\.name) == ["Bir", "İki"])
        #expect(movieCatalog.sections[1].items.allSatisfy { $0.categoryID == "https://site.test/filmler" })
        let seriesCatalog = try await client.catalog(for: .series)
        #expect(seriesCatalog.sections.map(\.category.name) == ["Ana sayfa", "Diziler"])
        #expect(seriesCatalog.sections[0].items.map(\.name) == ["Ev Dizisi"])
        #expect(seriesCatalog.sections[0].items.allSatisfy { $0.categoryID == "site" })
        #expect(seriesCatalog.sections[1].items.map(\.name) == ["Üç"])
        #expect(seriesCatalog.sections[1].items.allSatisfy { $0.categoryID == "https://site.test/diziler" })
        // Menü bağlantıları hiçbir içerik listesinde içerik olarak görünmez.
        for catalog in [movieCatalog, seriesCatalog] {
            for section in catalog.sections {
                #expect(!section.items.contains { ["Filmler", "Diziler"].contains($0.name) })
            }
        }
    }
}
