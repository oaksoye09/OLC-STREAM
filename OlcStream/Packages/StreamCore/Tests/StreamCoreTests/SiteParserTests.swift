import Foundation
import Testing

@testable import StreamCore

private final class FakeSite: HTTPFetching, @unchecked Sendable {
    let pages: [String: String]
    let statuses: [Int]
    var requests: [HTTPRequest] = []

    init(pages: [String: String], statuses: [Int] = []) {
        self.pages = pages
        self.statuses = statuses
    }

    func data(for request: HTTPRequest) async throws -> Data {
        requests.append(request)
        guard let body = pages[request.url.absoluteString] else { throw SourceError.httpStatus(statuses.first ?? 404) }
        return Data(body.utf8)
    }
}

private final class SwitchSite: HTTPFetching, @unchecked Sendable {
    let before: String
    let after: String
    var requests: [HTTPRequest] = []

    init(before: String, after: String) {
        self.before = before
        self.after = after
    }

    func data(for request: HTTPRequest) async throws -> Data {
        requests.append(request)
        let body = request.headers["Cookie"] == nil ? before : after
        return Data(body.utf8)
    }
}

private final class FakeSolver: SiteChallengeSolving, @unchecked Sendable {
    var solved = 0

    func solve(_ base: URL) async -> Bool {
        solved += 1
        return true
    }

    func cookie(for url: URL) async -> String? {
        solved == 0 ? nil : "cf_clearance=abc"
    }

    func pageHTML(for url: URL) async -> String? {
        nil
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

    @Test func menuLinkMatchesCategoryPage() {
        #expect(ScraperSite.isMenuLink("/film-arsivi", categoryPaths: ["/film-arsivi"]))
        #expect(!ScraperSite.isMenuLink("/film-arsivi"))
    }

    @Test func siteRequestLooksLikeBrowser() {
        let request = ScraperSiteClient.siteRequest(URL(string: "https://www.hdfilmcehennemi.is")!)
        #expect(request.headers["User-Agent"]?.contains("Safari") == true)
        #expect(request.headers["Accept"]?.contains("text/html") == true)
    }

    @Test func recognizesCloudflareChallenge() {
        #expect(ScraperSiteClient.isChallenge("<title>Just a moment...</title>"))
        #expect(ScraperSiteClient.isChallenge("<title>Just a moment...</title>\n<script>//cf-challenge</script>"))
        #expect(!ScraperSiteClient.isChallenge("<a href=\"/film/bir\">Bir</a>"))
    }

    @Test func cloudflareChallengeFailsWithoutSolver() async {
        let http = FakeSite(pages: ["https://www.hdfilmcehennemi.is": "<title>Just a moment...</title>"])
        let client = ScraperSiteClient(url: URL(string: "https://www.hdfilmcehennemi.is")!, http: http)
        await #expect(throws: SourceError.cloudflare) {
            _ = try await client.catalog(for: .movie)
        }
        #expect(http.requests.count == 1)
        #expect(http.requests.allSatisfy { $0.headers["User-Agent"]?.contains("Safari") == true })
    }

    @Test func cloudflareStatusOnHomeIsCloudflare() async {
        let http = FakeSite(pages: [:], statuses: [451])
        let client = ScraperSiteClient(url: URL(string: "https://www.hdfilmcehennemi.is")!, http: http)
        await #expect(throws: SourceError.cloudflare) {
            _ = try await client.catalog(for: .movie)
        }
    }

    @Test func solverPassesCloudflareAndRetriesWithCookie() async throws {
        let base = URL(string: "https://site.test")!
        let home = "<a href=\"/film/bir\">Bir</a>"
        let http = SwitchSite(before: "<title>Just a moment...</title>", after: home)
        // Doğrulama yokken çerez yok; doğrulama çözülünce çerez hazır.
        let solver = FakeSolver()
        let client = ScraperSiteClient(url: base, http: http, challenge: solver)
        let catalog = try await client.catalog(for: .movie)
        #expect(catalog.sections.flatMap(\.items).map(\.name) == ["Bir"])
        #expect(solver.solved == 1)
        #expect(http.requests.first?.headers["Cookie"] == nil)
        #expect(http.requests.last?.headers["Cookie"] == "cf_clearance=abc")
        #expect(http.requests.count == 2)
    }

    @Test func buildsSectionsFromCategories() async throws {
        let home = """
            <a href="/filmler">Filmler</a>
            <a href="/diziler">Diziler</a>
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
        #expect(seriesCatalog.sections.map(\.category.name) == ["Diziler"])
        #expect(seriesCatalog.sections[0].items.map(\.name) == ["Üç"])
        #expect(seriesCatalog.sections[0].items.allSatisfy { $0.categoryID == "https://site.test/diziler" })
        // Menü bağlantıları hiçbir içerik listesinde içerik olarak görünmez.
        for catalog in [movieCatalog, seriesCatalog] {
            for section in catalog.sections {
                #expect(!section.items.contains { ["Filmler", "Diziler"].contains($0.name) })
            }
        }
    }
}
