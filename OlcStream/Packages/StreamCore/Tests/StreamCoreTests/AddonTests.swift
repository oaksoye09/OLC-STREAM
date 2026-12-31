import Foundation
import Testing

@testable import StreamCore

private struct FakeAddon: HTTPFetching {
    let responses: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        guard let body = responses[request.url.absoluteString] else { throw SourceError.httpStatus(404) }
        return Data(body.utf8)
    }
}

private let base = "https://eklenti.test/anahtar"
private let manifest = #"""
    {"id":"test.eklenti","version":"1.0.0","name":"Deneme","types":["movie","series","tv"],
     "resources":["catalog","meta",{"name":"stream","types":["movie"],"idPrefixes":["d:"]}],
     "catalogs":[
       {"type":"movie","id":"kisa","name":"Kısa Filmler","extra":[{"name":"skip"},{"name":"genre"}]},
       {"type":"movie","id":"bozuk","name":"Bozuk"},
       {"type":"movie","id":"ara","name":"Arama","extra":[{"name":"search","isRequired":true}]},
       {"type":"series","id":"dizi","name":"Diziler"},
       {"type":"tv","id":"kanal","name":"Ulusal"}]}
    """#

@Suite struct AddonTests {
    @Test func readsMixedSectionsAndDefaultGenre() async throws {
        let sections = #"""
            {"id":"m","name":"Karışık","resources":["catalog","meta"],"catalogs":[
              {"type":"Türkçe","id":"son","name":"Filmler","extra":[{"name":"genre","isRequired":true,"options":["Tümü","Dublaj"]}]},
              {"type":"YouTube","id":"yt","name":"Videolar"}]}
            """#
        let client = try await connect(
            [
                "catalog/T%C3%BCrk%C3%A7e/son/genre=T%C3%BCm%C3%BC":
                    #"{"metas":[{"id":"tmdb:1","type":"movie","name":"Film"},{"id":"tmdb:2","type":"series","name":"Dizi"}]}"#,
                "meta/movie/tmdb%3A1": #"{"meta":{"id":"tmdb:1","imdb_id":"tt5","name":"Film","releaseInfo":"2026"}}"#,
                "meta/movie/tmdb:1": #"{"meta":{"id":"tmdb:1","imdb_id":"tt5","name":"Film","releaseInfo":"2026"}}"#,
            ], manifest: sections)
        let movies = try await client.catalog(for: .movie)
        #expect(movies.sections.map(\.category.name) == ["Türkçe: Filmler"])
        #expect(movies.sections.flatMap(\.items).map(\.name) == ["Film"])
        #expect(try await client.catalog(for: .series).sections.flatMap(\.items).map(\.name) == ["Dizi"])
        let title = try await client.title(kind: .movie, id: "tmdb:1")
        #expect(title.id == "tt5" && title.year == 2026)
    }

    private func connect(_ responses: [String: String] = [:], manifest: String = manifest) async throws -> AddonClient {
        let all = Dictionary(uniqueKeysWithValues: responses.map { ("\(base)/\($0.key).json", $0.value) })
            .merging(["\(base)/manifest.json": manifest]) { $1 }
        let url = try #require(AddonClient.manifestURL(from: "stremio://eklenti.test/anahtar/manifest.json"))
        return try await AddonClient.connect(url, http: FakeAddon(responses: all))
    }

    @Test(arguments: [
        "stremio://eklenti.test/anahtar/manifest.json", "eklenti.test/anahtar", " https://eklenti.test/anahtar/ ",
        "https://eklenti.test/anahtar/manifest.json?x=1",
    ])
    func acceptsAddressForms(address: String) {
        #expect(AddonClient.manifestURL(from: address)?.absoluteString == "\(base)/manifest.json")
    }

    @Test func rejectsOtherSchemes() {
        #expect(AddonClient.manifestURL(from: "ipfs://abc/manifest.json") == nil)
    }

    @Test func readsPagesAndSkipsBrokenCatalogs() async throws {
        let client = try await connect([
            "catalog/movie/kisa": #"{"metas":[{"id":"d:1","type":"movie","name":"Bir","genres":["Horror"]},{"id":"d:2","name":"İki"},{"name":"kimliksiz"}]}"#,
            "catalog/movie/kisa/skip=2": #"{"metas":[{"id":"d:2","name":"İki"},{"id":"d:3","name":"Üç"}]}"#,
            "catalog/movie/kisa/skip=3": #"{"metas":[]}"#,
        ])
        let catalog = try await client.catalog(for: .movie)
        #expect(catalog.sections.map(\.category.name) == ["Kısa Filmler"])
        #expect(catalog.sections[0].items.map(\.addonID) == ["d:1", "d:2", "d:3"])
        #expect(catalog.genres.map(\.genre) == [.horror])
    }

    @Test func reportsFailureWhenEveryCatalogFails() async throws {
        let client = try await connect()
        await #expect(throws: SourceError.httpStatus(404)) { try await client.catalog(for: .series) }
    }

    @Test func addonIdentitySurvivesMergeAndStorage() async throws {
        let client = try await connect(["catalog/tv/kanal": #"{"metas":[{"id":"d:k","name":"Kanal"}]}"#])
        let merged = Catalog(merging: [(sourceID: UUID(), catalog: try await client.catalog(for: .live))])
        let data = try JSONEncoder().encode(merged.snapshot)
        let restored = Catalog(try JSONDecoder().decode(Catalog.Snapshot.self, from: data))
        #expect(restored.sections.first?.items.first?.addonID == "d:k")
    }

    @Test func readsSeasons() async throws {
        let client = try await connect([
            "meta/series/d%3As": #"""
                {"meta":{"id":"d:s","type":"series","name":"Dizi","description":"Konu","videos":[
                  {"id":"d:s:0:1","title":"Özel","season":0,"episode":1},
                  {"id":"d:s:1:2","name":"İkinci","season":1,"number":2},
                  {"id":"d:s:1:1","season":1,"episode":1}]}}
                """#
        ])
        let details = try await client.seriesDetails(id: "d:s")
        #expect(details.plot == "Konu")
        #expect(details.seasons.map(\.number) == [1, 0])
        #expect(details.seasons[0].episodes.map(\.title) == ["1. bölüm", "İkinci"])
        #expect(details.seasons[0].episodes.map(\.addonID) == ["d:s:1:1", "d:s:1:2"])
    }

    @Test func picksFirstPlayableStream() async throws {
        let client = try await connect([
            "stream/movie/d%3A1": #"""
                {"streams":[{"infoHash":"abc"},{"url":"https://y.test/a.mkv"},
                  {"url":"https://y.test/gizli.mp4","behaviorHints":{"proxyHeaders":{"request":{"Referer":"x"}}}},
                  {"url":"https://y.test/a.mp4"}]}
                """#
        ])
        #expect(try await client.streams(kind: .movie, id: "d:1").first?.url.absoluteString == "https://y.test/a.mp4")
    }

    @Test func fallsBackToFormatsVLCOpens() async throws {
        let client = try await connect([
            "stream/movie/d%3A1": #"{"streams":[{"infoHash":"abc"},{"url":"https://y.test/a.mkv"}]}"#
        ])
        #expect(try await client.streams(kind: .movie, id: "d:1").first?.url.absoluteString == "https://y.test/a.mkv")
    }

    @Test(arguments: [
        (#"{"infoHash":"abc"}"#, AddonError.torrentOnly),
        (#"{"ytId":"kod"}"#, .onlyOnPage(URL(string: "https://www.youtube.com/watch?v=kod")!)),
        ("", .noStream),
    ])
    func explainsUnplayableStreams(streams: String, expected: AddonError) async throws {
        let client = try await connect(["stream/movie/d%3A1": #"{"streams":[\#(streams)]}"#])
        await #expect(throws: expected) { try await client.streams(kind: .movie, id: "d:1") }
    }

    @Test(arguments: [
        ("<html>", AddonError.notAnAddon),
        (#"{"id":"a","name":"A","resources":["stream"],"catalogs":[]}"#, .noCatalog),
        (#"{"id":"a","name":"A","resources":["stream"],"catalogs":[],"behaviorHints":{"configurationRequired":true}}"#, .needsConfiguration),
    ])
    func rejectsUnusableAddons(manifest: String, expected: AddonError) async throws {
        await #expect(throws: expected) { try await connect(manifest: manifest) }
    }

    @Test func acceptsAddonsWithoutStreams() async throws {
        let listsOnly = #"{"id":"a","name":"A","resources":["catalog","meta"],"catalogs":[{"type":"movie","id":"x"}]}"#
        #expect(try await !connect(manifest: listsOnly).hasStreams)
        #expect(try await connect().hasStreams)
    }

    @Test func describesItself() async throws {
        let details = try await connect().details
        #expect(details.version == "1.0.0")
        // Arama metni isteyen liste sayılmaz.
        #expect(details.catalogCount == 4)
    }
}
