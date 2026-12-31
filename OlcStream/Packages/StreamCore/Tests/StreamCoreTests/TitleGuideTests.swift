import Foundation
import Testing

@testable import StreamCore

private struct GuideServer: HTTPFetching {
    let answers: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        guard let answer = answers[request.url.path] else { throw SourceError.httpStatus(404) }
        return Data(answer.utf8)
    }
}

@Suite struct TitleGuideTests {
    @Test(arguments: [
        ("TR | Milyonluk Bebek (2004)", "Milyonluk Bebek", 2004),
        ("NF: Dune: Part Two - 2024", "Dune: Part Two", 2024),
        ("[TR] Rüzgâr 4K", "Rüzgâr", nil),
        ("4K: Yer Altı (2019) [Dublaj] 1080p", "Yer Altı", 2019),
        ("Blade Runner 2049", "Blade Runner 2049", nil),
        ("2012 (2009)", "2012", 2009),
        ("Dune: Part Two", "Dune: Part Two", nil),
        ("Molly | 1999 | TR-EN", "Molly", 1999),
        ("IT | 2017 | TR-EN", "IT", 2017),
        ("TR | Ayla | 2017 | TR Dublaj 1080p", "Ayla", 2017),
        ("Ad | Alt başlık", "Ad | Alt başlık", nil),
    ])
    func readsProviderNames(raw: String, name: String, year: Int?) {
        let title = ProviderTitle(raw)
        #expect(title.name == name)
        #expect(title.year == year)
    }

    private let server = GuideServer(answers: [
        "/catalog/movie/top/search=Milyonluk Bebek.json": """
            {"metas":[{"id":"tt2","name":"Million Dollar Baby","releaseInfo":"1941"},
                      {"id":"tt1","name":"Million Dollar Baby","releaseInfo":"2004"}]}
            """,
        "/meta/movie/tt1.json": """
            {"meta":{"id":"tt1","name":"Million Dollar Baby","releaseInfo":"2004","imdbRating":"8.1","moviedb_id":70,
             "director":null,"genres":["Drama"],"cast":["Hilary Swank"],"trailers":[{"source":"abc","type":"Trailer"}]}}
            """,
        "/meta/movie/tt2.json": #"{"meta":{"id":"tt2","name":"Million Dollar Baby","releaseInfo":"1941","moviedb_id":9}}"#,
    ])

    @Test func findsTurkishNameByYearOrID() async throws {
        let guide = TitleGuide(http: server)
        let byYear = try await guide.find(TitleHint(names: ["TR | Milyonluk Bebek (2004)"]), kind: .movie)
        #expect(byYear?.rating == 8.1)
        #expect(byYear?.trailerID == "abc")
        let byID = try await guide.find(TitleHint(names: ["Milyonluk Bebek"], tmdbID: 70), kind: .movie)
        #expect(byID?.id == "tt1")
    }

    @Test func leavesDoubtfulMatchesOut() async throws {
        let guide = TitleGuide(http: server)
        #expect(try await guide.find(TitleHint(names: ["Milyonluk Bebek"]), kind: .movie) == nil)
        #expect(try await guide.find(TitleHint(names: ["Milyonluk Bebek (2010)"]), kind: .movie) == nil)
        #expect(try await guide.find(TitleHint(names: ["Milyonluk Bebek"], tmdbID: 5), kind: .movie) == nil)
    }
}
