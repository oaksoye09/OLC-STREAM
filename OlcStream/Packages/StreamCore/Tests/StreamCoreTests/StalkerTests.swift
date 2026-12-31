import Foundation
import Testing

@testable import StreamCore

private actor Portal: HTTPFetching {
    let answers: [String: String]
    private(set) var requests: [HTTPRequest] = []
    private var tokens = 0
    /// Bu kadar istekten sonra anahtar bir kez geçersiz olur.
    private var expiresAfter: Int?

    init(_ answers: [String: String], expiresAfter: Int? = nil) {
        self.answers = answers
        self.expiresAfter = expiresAfter
    }

    func data(for request: HTTPRequest) async throws -> Data {
        requests.append(request)
        guard request.url.path == "/portal.php" else { throw SourceError.httpStatus(404) }
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { query.first { $0.name == name }?.value ?? "" }
        if value("action") == "handshake" {
            tokens += 1
            return Data(#"{"js":{"token":"T\#(tokens)"}}"#.utf8)
        }
        if let left = expiresAfter {
            expiresAfter = left > 0 ? left - 1 : nil
            if left == 0 { return Data("Authorization failed.".utf8) }
        }
        guard request.headers["Authorization"] == "Bearer T\(tokens)",
            request.headers["Cookie"]?.contains("mac=00%3A1A%3A79%3AAB%3ACD%3AEF") == true
        else { return Data("Authorization failed.".utf8) }
        var key = "\(value("type")).\(value("action"))"
        if !value("movie_id").isEmpty { key += ".\(value("movie_id"))" }
        if let page = Int(value("p")), page > 1 { key += ".\(page)" }
        return Data((answers[key] ?? #"{"js":[]}"#).utf8)
    }
}

struct StalkerTests {
    private let answers = [
        "stb.get_profile": #"{"js":{"id":1,"block_msg":""}}"#,
        "itv.get_genres": #"{"js":[{"id":"*","title":"All"},{"id":"5","title":"Haber"}]}"#,
        "itv.get_all_channels": #"""
            {"js":{"data":[
              {"id":"7","name":"Kanal A","cmd":"ffrt http://localhost/ch/7_","tv_genre_id":"5","logo":"a b.png"},
              {"id":8,"name":"Kanal B","cmd":"ffmpeg http://yayin.test/ali/gizli/8","tv_genre_id":"5","logo":"https://r.test/b.png"}]}}
            """#,
        "itv.create_link": #"{"js":{"cmd":"ffmpeg http://yayin.test/play/live.php?stream=7&extension=ts"}}"#,
        "itv.get_short_epg": #"{"js":[{"name":"Sonra","start_timestamp":200,"stop_timestamp":300},{"name":"Şimdi","start_timestamp":"100","stop_timestamp":"200"}]}"#,
        "vod.get_categories": #"{"js":[{"id":"1","title":"Dram"}]}"#,
        "vod.get_ordered_list": #"""
            {"js":{"total_items":"3","data":[
              {"id":"20","name":"Film","cmd":"eyJ0Ijoidm9kIn0=","time":"95","description":"Konu","screenshot_uri":"/posters/20.jpg"},
              {"id":"21","name":"Dizi","is_series":"1","cmd":"x"}]}}
            """#,
        "vod.get_ordered_list.2": #"{"js":{"total_items":"3","data":[{"id":"22","name":"Film 2","cmd":"y"}]}}"#,
        "vod.create_link": #"{"js":{"cmd":"http://yayin.test/film.mkv"}}"#,
        "series.get_categories": #"{"js":[{"id":"3","title":"Diziler"}]}"#,
        "series.get_ordered_list": #"{"js":{"total_items":1,"data":[{"id":"30:30","name":"Dizi","description":"Özet"}]}}"#,
        "series.get_ordered_list.30:30": #"""
            {"js":{"data":[{"id":"30:2","name":"Season 2","cmd":"s2","series":[1]},{"id":"30:1","name":"Season 1","cmd":"s1","series":[2,"1"]}]}}
            """#,
    ]

    private func client(_ portal: Portal) throws -> StalkerClient {
        StalkerClient(account: try StalkerAccount(portal: "http://p.test/c/", mac: "00-1a-79-ab-cd-ef"), http: portal)
    }

    @Test func readsAccount() throws {
        let account = try StalkerAccount(portal: "p.test:8080/stalker_portal/c/index.html", mac: "001a79abcdef")
        #expect(account.portal.absoluteString == "https://p.test:8080/stalker_portal/c")
        #expect(account.mac == "00:1A:79:AB:CD:EF")
        #expect(account.endpoints.first == "https://p.test:8080/stalker_portal/server/load.php")
        #expect(account.withoutEncryption?.portal.scheme == "http")
        #expect(!"\(account)".contains("79"))
        #expect(throws: SourceError.invalidMAC) { try StalkerAccount(portal: "p.test", mac: "00:1A:79:") }
        #expect(throws: SourceError.invalidAddress) { try StalkerAccount(portal: "ftp://p.test", mac: "001a79abcdef") }
    }

    @Test func opensChannels() async throws {
        let client = try client(Portal(answers))
        try await client.authenticate()
        let catalog = try await client.catalog(for: .live)
        #expect(catalog.sections.map(\.category.name) == ["Haber"])
        let items = catalog.sections[0].items
        #expect(items.map(\.name) == ["Kanal A", "Kanal B"])
        #expect(items[0].artworkURL?.absoluteString == "http://p.test/misc/logos/320/a%20b.png")
        // Adresinde kullanıcı bilgisi olan komut öğeye yazılmaz.
        #expect(items[1].addonID == "#live-8")
        #expect(try await client.streamURL(for: items[0]).absoluteString == "http://yayin.test/play/live.php?stream=7&extension=ts")
        #expect(try await client.programmes(channelID: 7).map(\.title) == ["Şimdi", "Sonra"])
    }

    @Test func findsHiddenCommandAfterRestart() async throws {
        let item = try #require(try await client(Portal(answers)).catalog(for: .live).sections[0].items.last)
        let portal = Portal(answers)
        _ = try await client(portal).streamURL(for: item)
        let link = await portal.requests.last { $0.url.query?.contains("create_link") == true }
        #expect(link?.url.query?.contains("yayin.test%2Fali%2Fgizli%2F8") == true)
    }

    @Test func readsMoviesPageByPage() async throws {
        let client = try client(Portal(answers))
        let items = try await client.catalog(for: .movie).sections.flatMap(\.items)
        #expect(items.map(\.name) == ["Film", "Film 2"])
        #expect(items[0].artworkURL?.absoluteString == "http://p.test/posters/20.jpg")
        let details = await client.movieDetails(items[0])
        #expect(details.plot == "Konu")
        #expect(details.duration == "95 dk")
        #expect(try await client.streamURL(for: items[0]).absoluteString == "http://yayin.test/film.mkv")
    }

    @Test func readsSeasons() async throws {
        let portal = Portal(answers)
        let client = try client(portal)
        let item = try #require(try await client.catalog(for: .series).sections.first?.items.first)
        let details = try await client.seriesDetails(item)
        #expect(details.plot == "Özet")
        #expect(details.seasons.map(\.number) == [1, 2])
        #expect(details.seasons[0].episodes.map(\.number) == [1, 2])
        _ = try await client.streamURL(for: details.seasons[0].episodes[1])
        let query = await portal.requests.last?.url.query
        #expect(query?.contains("cmd=s1&series=2") == true)
    }

    @Test func renewsExpiredToken() async throws {
        let client = try client(Portal(answers, expiresAfter: 1))
        try await client.authenticate()
        let channels = try await client.catalog(for: .live)
        #expect(channels.sections.count == 1)
    }

    @Test func rejectsUnknownMAC() async throws {
        let client = try client(Portal([:]))
        await #expect(throws: SourceError.invalidCredentials) { try await client.authenticate() }
        var blocked = answers
        blocked["stb.get_profile"] = #"{"js":{"block_msg":"Kapalı"}}"#
        let other = try self.client(Portal(blocked))
        await #expect(throws: SourceError.accountInactive(status: "Kapalı")) { try await other.authenticate() }
    }
}
