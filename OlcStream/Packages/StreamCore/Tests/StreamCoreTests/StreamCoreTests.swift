import Foundation
import Testing

@testable import StreamCore

/// Gerçek sunucu yerine `action` değerine göre hazır yanıt döner.
private struct FakeServer: HTTPFetching {
    var responses: [String: String]

    func data(for request: HTTPRequest) async throws -> Data {
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let action = query.first { $0.name == "action" }?.value ?? "login"
        guard let body = responses[action] else { throw SourceError.httpStatus(404) }
        return Data(body.utf8)
    }
}

private func client(_ responses: [String: String]) throws -> XtreamClient {
    XtreamClient(
        account: try XtreamAccount(server: "http://ornek.test:8080", username: "ali", password: "gizli"),
        http: FakeServer(responses: responses))
}

@Suite struct AccountTests {
    @Test(arguments: [
        ("ornek.test:8080", "https://ornek.test:8080"),
        (" http://ornek.test:8080/ ", "http://ornek.test:8080"),
        ("HTTP://ornek.test/player_api.php?username=x&password=y", "http://ornek.test"),
        ("https://ornek.test/panel/", "https://ornek.test/panel"),
    ])
    func normalizesServer(input: String, expected: String) throws {
        let account = try XtreamAccount(server: input, username: "ali", password: "p")
        #expect(account.server.absoluteString == expected)
    }

    @Test(arguments: ["", "ftp://ornek.test", "http://", "iki kelime"])
    func rejectsInvalidServer(input: String) {
        #expect(throws: SourceError.invalidAddress) {
            try XtreamAccount(server: input, username: "ali", password: "p")
        }
    }

    @Test func requiresCredentials() {
        #expect(throws: SourceError.missingCredentials) {
            try XtreamAccount(server: "ornek.test", username: " ", password: "p")
        }
    }

    @Test func encodesSpecialCharacters() throws {
        let account = try XtreamAccount(server: "http://ornek.test", username: "a@b", password: "p/ş&?+#1")
        #expect(account.liveURL(id: 7).absoluteString == "http://ornek.test/live/a%40b/p%2F%C5%9F%26%3F%2B%231/7.m3u8")
        #expect(
            account.apiURL(action: "x").absoluteString
                == "http://ornek.test/player_api.php?username=a%40b&password=p%2F%C5%9F%26%3F%2B%231&action=x")
    }

    @Test func buildsStreamAddresses() throws {
        let account = try XtreamAccount(server: "http://ornek.test:80", username: "u", password: "p")
        #expect(account.movieURL(id: 1, fileExtension: "mp4").absoluteString == "http://ornek.test:80/movie/u/p/1.mp4")
        #expect(account.episodeURL(id: 2, fileExtension: "mkv").absoluteString == "http://ornek.test:80/series/u/p/2.mkv")
    }

    @Test func readsAccountFromPlaylistLink() throws {
        let link = try #require(URL(string: "http://ornek.test:8080/get.php?username=ali&password=p%26q&type=m3u_plus&output=ts"))
        let account = try #require(XtreamAccount(playlistURL: link))
        #expect(account.server.absoluteString == "http://ornek.test:8080")
        #expect(account.username == "ali")
        #expect(account.password == "p&q")
        #expect(XtreamAccount(playlistURL: try #require(URL(string: "http://ornek.test/liste.m3u"))) == nil)
    }

    @Test func dropsEncryptionOnlyWhenAsked() throws {
        let account = try XtreamAccount(server: "ornek.test:8080", username: "u", password: "p")
        #expect(account.usesEncryption)
        #expect(account.withoutEncryption?.server.absoluteString == "http://ornek.test:8080")
    }

    @Test func descriptionHidesPassword() throws {
        let account = try XtreamAccount(server: "ornek.test", username: "ali", password: "cokgizli")
        #expect(!"\(account)".contains("cokgizli"))
        #expect(!String(reflecting: account).contains("cokgizli"))
        #expect(!String(reflecting: SourceSecret.xtream(account)).contains("cokgizli"))
    }
}

@Suite struct ClientTests {
    @Test func acceptsActiveAccount() async throws {
        let status = try await client([
            "login": #"{"user_info":{"auth":"1","status":"Active","exp_date":"1800000000","max_connections":"2","active_cons":"1"},"server_info":{}}"#
        ]).authenticate()
        #expect(status.expiry == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(status.maxConnections == 2)
        #expect(status.activeConnections == 1)
    }

    @Test func acceptsAccountWithoutExpiry() async throws {
        let status = try await client([
            "login": #"{"user_info":{"auth":1,"status":"Active","exp_date":null}}"#
        ]).authenticate()
        #expect(status.expiry == nil)
    }

    @Test(arguments: [
        (#"{"user_info":{"auth":0}}"#, SourceError.invalidCredentials),
        (#"{"user_info":[]}"#, .invalidCredentials),
        (#"{"user_info":{"auth":1,"status":"Expired"}}"#, .accountInactive(status: "Expired")),
        ("<html></html>", .unexpectedResponse),
        ("{}", .unexpectedResponse),
    ])
    func rejectsBadLogin(body: String, expected: SourceError) async throws {
        let client = try client(["login": body])
        await #expect(throws: expected) { try await client.authenticate() }
    }

    @Test func loadsLiveCatalogDespiteMixedTypes() async throws {
        let catalog = try await client([
            "get_live_categories": #"[{"category_id":"1","category_name":"Haber"},{"category_id":2,"category_name":"Spor"},{"category_id":"3","category_name":"Boş"}]"#,
            "get_live_streams": #"""
                [{"stream_id":10,"name":"Kanal A","added":"1766880000","stream_icon":"https://ornek.test/a.png","category_id":"1"},
                 {"stream_id":"11","name":"Kanal B","stream_icon":"","category_id":2},
                 {"name":"numarasız"},
                 {"stream_id":12,"name":null,"category_id":null}]
                """#,
        ]).catalog(for: .live)
        #expect(catalog.sections.map(\.category.name) == ["Haber", "Spor", "Diğer"])
        #expect(catalog.sections.map(\.items.count) == [1, 1, 1])
        #expect(catalog.item(id: "live-10")?.artworkURL?.absoluteString == "https://ornek.test/a.png")
        #expect(catalog.item(id: "live-11")?.artworkURL == nil)
    }

    @Test func readsCategoryFromListWhenMissing() async throws {
        let catalog = try await client([
            "get_live_categories": #"[{"category_id":"7","category_name":"TR Sinema"}]"#,
            "get_live_streams": #"""
                [{"stream_id":1,"name":"Bir","category_id":null,"category_ids":[99,7]},
                 {"stream_id":2,"name":"İki","category_id":"55","category_ids":["7"]}]
                """#,
        ]).catalog(for: .live)
        #expect(catalog.sections.map(\.category.name) == ["TR Sinema"])
    }

    @Test func filmChannelsWithoutCategoryGoToFilms() {
        let names = ["TR: Realbox Vizyon", "TR: Realbox Action", "TR: Realbox Comedy", "TR: Realbox Gold", "TR: Bambaşka"]
        let items = names.enumerated().map {
            MediaItem(id: "\($0)", kind: .live, name: $1, categoryID: Catalog.uncategorizedID, remoteID: $0)
        }
        let sections = Catalog(categories: [], items: items).liveSections
        #expect(sections.first { $0.title == "Kanallar" }?.channels.map(\.name) == ["TR: Bambaşka"])
        #expect(sections.first { $0.group == .movies }?.channels.count == 4)
        // Kategorileri olan hesapta uydurma kategori görünmez, kanal aramada bulunur.
        let news = MediaItem(id: "h", kind: .live, name: "Haber Bir", categoryID: "1", remoteID: 9)
        let catalog = Catalog(categories: [MediaCategory(id: "1", name: "Haber")], items: items + [news])
        #expect(catalog.liveSections.map(\.title).contains("Kanallar") == false)
        #expect(catalog.item(id: "4") != nil)
        let sport = MediaItem(id: "s", kind: .live, name: "TR: beIN Sports 1", categoryID: Catalog.uncategorizedID, remoteID: 8)
        #expect(Catalog(categories: [], items: [sport]).liveSections.map(\.group) == [.sport])
        // Hesabın kendi kategorisine koyduğu Realbox yerinde kalır.
        let placed = items.map { MediaItem(id: $0.id, kind: .live, name: $0.name, categoryID: "v", remoteID: 1) }
        #expect(Catalog(categories: [MediaCategory(id: "v", name: "VIP")], items: placed).liveSections.map(\.title) == ["VIP"])
    }

    @Test(arguments: ["null", "{}", "false", "[]"])
    func treatsOddEmptyListsAsEmpty(body: String) async throws {
        let catalog = try await client(["get_vod_categories": body, "get_vod_streams": body]).catalog(for: .movie)
        #expect(catalog.isEmpty)
    }

    @Test func loadsMovieAndDetails() async throws {
        let client = try client([
            "get_vod_categories": #"[{"category_id":"5","category_name":"Belgesel"}]"#,
            "get_vod_streams": #"{"1":{"stream_id":2,"name":"İkinci","category_id":"5","container_extension":"mkv"},"0":{"stream_id":1,"name":"Birinci","category_id":"5","container_extension":"mp4"}}"#,
            "get_vod_info": #"{"info":{"plot":"Konu","genre":"","releasedate":"2024-01-01","duration":"01:30:00"},"movie_data":{}}"#,
        ])
        let catalog = try await client.catalog(for: .movie)
        #expect(catalog.sections.first?.items.map(\.name) == ["Birinci", "İkinci"])
        #expect(catalog.item(id: "movie-2")?.fileExtension == "mkv")
        let details = try await client.movieDetails(id: 1)
        #expect(details.plot == "Konu")
        #expect(details.genre == nil)
    }

    @Test(arguments: [
        #"{"info":{"plot":"Konu"},"episodes":{"10":[{"id":"30","episode_num":1}],"2":[{"id":"20","episode_num":"1","title":"Başlangıç","container_extension":"mp4","info":{"duration":"00:40:00","plot":"Özet"}},{"id":21,"info":[]}]}}"#,
        #"{"info":{"plot":"Konu"},"episodes":[[{"id":"20","season":2,"episode_num":1,"title":"Başlangıç","container_extension":"mp4","info":{"duration":"00:40:00","plot":"Özet"}},{"id":"21","season":2}],[{"id":"30","season":10}]]}"#,
    ])
    func loadsSeasonsInOrder(body: String) async throws {
        let details = try await client(["get_series_info": body]).seriesDetails(id: 1)
        #expect(details.seasons.map(\.number) == [2, 10])
        #expect(details.seasons[0].episodes.map(\.id) == [20, 21])
        #expect(details.seasons[0].episodes[0].title == "Başlangıç")
        #expect(details.seasons[0].episodes[0].duration == "00:40:00")
        #expect(details.seasons[0].episodes[0].plot == "Özet")
        #expect(details.seasons[0].episodes[1].title == "2. bölüm")
    }

    @Test func decodesProgrammeTitles() async throws {
        let title = Data("Akşam Haberleri".utf8).base64EncodedString()
        let programmes = try await client([
            "get_short_epg": #"{"epg_listings":[{"title":"\#(title)","start_timestamp":"200","stop_timestamp":"300"},{"title":"Düz metin!","start_timestamp":100,"stop_timestamp":200},{"title":"bozuk"}]}"#
        ]).programmes(liveID: 1)
        #expect(programmes.map(\.title) == ["Düz metin!", "Akşam Haberleri"])
    }
}

@Suite struct PlaylistTests {
    @Test func readsAttributesAndGroups() throws {
        let text = "\u{FEFF}#EXTM3U\r\n"
            + "#EXTINF:-1 tvg-id=\"a\" tvg-logo=\"http://ornek.test/a.png\" group-title=\"Haber, Yerel\",Kanal A, HD\r\n"
            + "#EXTVLCOPT:http-user-agent=x\r\n"
            + "http://ornek.test/a.m3u8\r\n"
            + "#EXTINF:-1,Kanal B\r\n#EXTGRP:Spor\r\nhttps://ornek.test/b.m3u8\r\n"
            + "#EXTINF:-1 tvg-name=\"Kanal C\",\r\nhttps://ornek.test/c.m3u8\r\n"
            + "#EXTINF:-1,Yerel dosya\r\nfile:///etc/passwd\r\n"
        let catalog = try M3UPlaylist.catalog(from: text)
        #expect(catalog.sections.map(\.category.name) == ["Haber, Yerel", "Spor", "Diğer"])
        #expect(catalog.sections.flatMap(\.items).map(\.name) == ["Kanal A, HD", "Kanal B", "Kanal C"])
        #expect(catalog.sections[0].items[0].artworkURL?.absoluteString == "http://ornek.test/a.png")
    }

    @Test func givesDuplicatesDistinctIDsWithoutAddress() throws {
        let catalog = try M3UPlaylist.catalog(
            from: "#EXTM3U\n#EXTINF:-1,A\nhttp://x.test/live/ali/gizli/1.m3u8\n#EXTINF:-1,A\nhttp://x.test/live/ali/gizli/2.m3u8")
        let items = catalog.sections.flatMap(\.items)
        #expect(Set(items.map(\.id)).count == 2)
        let saved = String(decoding: try JSONEncoder().encode(items), as: UTF8.self)
        #expect(!saved.contains("gizli"))
    }

    @Test(arguments: ["", "<html></html>", "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nhttps://x.test/1.ts"])
    func rejectsOtherContent(text: String) {
        #expect(throws: SourceError.notAPlaylist) { try M3UPlaylist.catalog(from: text) }
    }

    @Test func readsLargePlaylistQuickly() throws {
        let entries = (0..<30_000).map {
            "#EXTINF:-1 tvg-id=\"\($0)\" tvg-logo=\"http://x.test/\($0).png\" group-title=\"Grup \($0 % 100)\",Kanal \($0)\nhttp://x.test/\($0).m3u8"
        }
        let start = ContinuousClock.now
        let catalog = try M3UPlaylist.catalog(from: Data(("#EXTM3U\n" + entries.joined(separator: "\n")).utf8))
        #expect(catalog.sections.count == 100)
        #expect(catalog.search("kanal 29999").count == 1)
        #expect(ContinuousClock.now - start < .seconds(20))
    }
}

@Suite struct CatalogTests {
    @Test(arguments: ["istanbul", "ISTANBUL", "İstanbul", "ıstanbul", "haber istan"])
    func searchIgnoresTurkishCase(query: String) {
        let item = MediaItem(id: "1", kind: .live, name: "İSTANBUL Haber", categoryID: "x")
        #expect(Catalog(categories: [], items: [item]).search(query) == [item])
    }

    private let channels = (1...3).map { MediaItem(id: "\($0)", kind: .live, name: "K\($0)", categoryID: "x") }

    @Test func stepsThroughChannelsAndWraps() {
        #expect(channels.neighbor(of: channels[0], step: 1) == channels[1])
        #expect(channels.neighbor(of: channels[2], step: 1) == channels[0])
        #expect(channels.neighbor(of: channels[0], step: -1) == channels[2])
        #expect([channels[0]].neighbor(of: channels[0], step: 1) == nil)
    }

    @Test func snapshotKeepsCategoriesAndOrder() throws {
        let other = MediaItem(id: "9", kind: .live, name: "Başka", categoryID: "yok")
        let catalog = Catalog(categories: [MediaCategory(id: "x", name: "Haber")], items: channels + [other])
        let data = try JSONEncoder().encode(catalog.snapshot)
        let restored = Catalog(try JSONDecoder().decode(Catalog.Snapshot.self, from: data))
        #expect(restored.sections.map(\.category.name) == ["Haber", "Diğer"])
        #expect(restored.section(containing: channels[1])?.items == channels)
        #expect(restored.section(containing: other)?.items == [other])
    }

    @Test func mergesAccountsByCategoryName() throws {
        func catalog(_ names: [String], channel: String) -> Catalog {
            Catalog(
                categories: names.enumerated().map { MediaCategory(id: "\($0.offset)", name: $0.element) },
                items: names.indices.map {
                    MediaItem(id: "live-\($0)", kind: .live, name: channel, categoryID: "\($0)", remoteID: $0)
                })
        }
        let home = UUID()
        let work = UUID()
        let merged = Catalog(merging: [
            (home, catalog(["TR | SPOR", "Haber", "DE: Spor"], channel: "Kanal A")),
            (work, catalog(["Belgesel", "[TR] Spor", "HABER ", "Spor HD"], channel: "Kanal B")),
        ])
        #expect(merged.sections.map(\.category.name) == ["TR | SPOR", "Haber", "DE: Spor", "Belgesel", "Spor HD"])
        #expect(merged.sections[0].items.map(\.sourceID) == [home, work])
        #expect(Set(merged.sections.flatMap(\.items).map(\.id)).count == 7)
        let item = try #require(merged.item(id: "\(work)/live-1"))
        #expect(item.remoteID == 1)
        #expect(merged.section(containing: item)?.items.count == 2)
    }

    @Test func keepsUnreadableCategoryNamesApart() {
        let odd = Catalog(
            categories: [MediaCategory(id: "1", name: "★★★")],
            items: [MediaItem(id: "a", kind: .live, name: "A", categoryID: "1")])
        #expect(Catalog(merging: [(UUID(), odd), (UUID(), odd)]).sections.count == 2)
    }

    @Test(arguments: [
        ("TR | ULUSAL HD", LiveGroup.national), ("Spor Kanalları", .sport), ("BEIN SPORTS", .sport),
        ("DE: Sport", .abroad), ("Almanya", .abroad), ("YURT DIŞI", .abroad), ("ÇOCUK", .kids),
        ("Sinema & Dizi", .movies), ("Haber - Spor", .other), ("Yerel", .local), ("4K", .other),
        ("Sinema: beIN", .movies), ("beIN Spor", .sport), ("beIN Film - Spor", .other), ("TR: beIN", .sport),
        ("NETFLIX", .movies), ("7/24 KANALLAR", .movies), ("Dini Kanallar", .religion), ("XXX Movies", .other), ("TR ⚡ Premium Seriler", .movies), ("Formula 1", .sport), ("Serie A", .other),
    ])
    func groupsLiveCategories(name: String, expected: LiveGroup) {
        #expect(LiveGroup(categoryName: name) == expected)
    }

    @Test func liveGroupsKeepEveryCategory() {
        let names = ["TR: Spor", "Bein Sports", "Radyo", "Haber"]
        let catalog = Catalog(
            categories: names.map { MediaCategory(id: $0, name: $0) },
            items: names.map { MediaItem(id: $0, kind: .live, name: $0, categoryID: $0) })
        #expect(catalog.liveSections.map(\.group) == [.sport, .news, .radio])
        #expect(catalog.liveSections.flatMap(\.sections).count == names.count)
    }

    @Test func filmChannelsLeaveMixedCategories() throws {
        func item(_ name: String, _ category: String) -> MediaItem {
            MediaItem(id: name, kind: .live, name: name, categoryID: category)
        }
        let catalog = Catalog(
            categories: ["TR: beIN", "4K", "FHD", "Karma"].map { MediaCategory(id: $0, name: $0) },
            items: [
                item("beIN Movies Stars", "TR: beIN"), item("beIN Sports 1", "TR: beIN"), item("Sinema TV", "4K"), item("Kanal A", "FHD"),
                item("Movie Smart", "Karma"), item("Kanal B", "Karma"),
            ])
        func names(_ group: LiveGroup) -> [String] { catalog.liveSections.first { $0.group == group }?.channels.map(\.name) ?? [] }
        #expect(names(.movies).isEmpty)
        #expect(names(.sport) == ["beIN Movies Stars", "beIN Sports 1"])
        #expect(catalog.liveSections.map(\.title) == ["Spor", "4K", "FHD", "Karma"])
        #expect(catalog.liveSections.flatMap(\.sections).count == 4)
        let film = item("Movie Smart", "Karma")
        #expect(catalog.channels(around: film).map(\.name) == ["Movie Smart", "Kanal B"])
    }

    @Test(arguments: [
        ("HD: beIN MOVIES PREMIERE 2", LiveGroup?.some(.movies)), ("TR: TRT1 HD", .national), ("TV8.5 FHD", .national), ("4K TRT Haber", .news),
        ("Star Gurme", nil), ("Star TV", .national), ("beIN 1 HD", .sport), ("NBA TV", .sport), ("NTV HD", .news), ("NTV Spor", .sport),
        ("DE: ProSieben", .abroad), ("Cartoon Network", .kids), ("Nat Geo Wild", .documentary), ("Number 1 Türk", .music),
        ("TRT 4K", .national), ("Kanal 23", nil), ("Radyo Fenomen", .radio), ("TR: KEMAL SUNAL FHD", .movies), ("Şener Şen", .movies), ("Jason Statham 2", .movies), ("XXX Film", nil),
        ("F1: B**n Sp*rts 4 FHD [tr]", .sport), ("F1: ALEX Albon | Williams HD", .sport), ("En Çok İzlenenler", .movies), ("En Yüksek Puanlılar", .movies),
        ("En Güzel Adalar", .documentary), ("TR: Ercan Saatci ile Cok Akustik", .music), ("TR: Eyyvah Eyvah", .movies), ("ErenAktan | Kick", nil),
        ("TR: Eyüp Zalpaşa", nil),
    ])
    func sortsChannelsByName(name: String, expected: LiveGroup?) {
        #expect(LiveGroup(channelName: name) == expected)
    }

    /// Bir hesabın "4K"ya koyduğu kanal orada kalır, öteki hesabın Belgesel'inde de görünür.
    @Test func mixedCategoryFollowsOtherAccounts() {
        func account(_ category: String) -> Catalog {
            Catalog(
                categories: [MediaCategory(id: category, name: category)],
                items: [MediaItem(id: category, kind: .live, name: "Doğa Dünyası", categoryID: category)])
        }
        let catalog = Catalog(merging: [(UUID(), account("4K")), (UUID(), account("Belgesel"))])
        #expect(catalog.liveSections.filter { !$0.channels.isEmpty }.map(\.title) == ["Belgesel", "4K"])
    }

    /// Yalnızca kategorinin adına bakılır: içinde film kanalları olan "VIP" kendi adıyla durur.
    @Test func filmChannelsAreFoundInEveryAccount() {
        func catalog(_ kind: MediaKind, _ groups: [(String, [String])]) -> Catalog {
            Catalog(
                categories: groups.map { MediaCategory(id: $0.0, name: $0.0) },
                items: groups.flatMap { group in
                    group.1.map { MediaItem(id: "\(group.0)/\($0)", kind: kind, name: $0, categoryID: group.0) }
                })
        }
        let films = Catalog.filmNames(in: [catalog(.movie, [("Yerli", ["TR: Neşeli Günler (1978)", "NF: Babam ve Oğlum (2005)", "Star"])])])
        let live = Catalog(
            merging: [(UUID(), catalog(.live, [
                ("ꜱɪɴᴇᴍᴀ", ["Kanal Bir"]), ("TRSinema", ["Kanal İki"]), ("Sinema & Belgesel", ["Kanal Üç", "Discovery"]),
                ("4K", ["TR: Neşeli Günler HD", "Kanal Dört", "TRT 1", "ATV"]),
                ("VIP", ["Babam ve Oğlum", "Kemal Sunal", "TR: Eyyvah Eyvah", "Züğürt Ağa"]),
            ]))], films: films)
        func names(_ group: LiveGroup) -> Set<String> { Set(live.liveSections.first { $0.group == group }?.channels.map(\.name) ?? []) }
        #expect(names(.movies) == ["Kanal Bir", "Kanal İki"])
        #expect(live.liveSections.map(\.title) == ["Film ve Dizi", "Sinema & Belgesel", "4K", "VIP"])
        #expect(live.liveSections.last?.channels.count == 4)
    }

    @Test func liveGroupsJoinEveryAccount() throws {
        let (home, work) = (UUID(), UUID())
        func account(_ category: String, _ names: [String]) -> Catalog {
            Catalog(
                categories: [MediaCategory(id: category, name: category)],
                items: names.map { MediaItem(id: $0, kind: .live, name: $0, categoryID: category) })
        }
        let catalog = Catalog(merging: [
            (home, account("TR: Spor", ["TR: S Sport 1", "TR: beIN Sports 2"])), (work, account("Bein Sports", ["beIN Sports 1", "TR: S Sport 1"])),
        ])
        let sport = try #require(catalog.liveSections.first { $0.group == .sport })
        #expect(sport.sections.count == 2)
        #expect(sport.channels.map(\.name) == ["TR: S Sport 1", "TR: beIN Sports 2", "beIN Sports 1"])
        #expect(catalog.channels(around: sport.channels[0]) == sport.channels)
        #expect(Set(sport.channels.map(\.id)).count == sport.channels.count)
    }

    @Test(arguments: [
        ("Drama, Sci-Fi & Fantasy", [Genre.drama, .scienceFiction, .fantasy]), ("Korku / Gerilim", [.horror, .thriller]),
        ("BİLİM KURGU", [.scienceFiction]), ("Warner Bros", []), ("Netflix", []), ("Suç", [.crime]),
    ])
    func readsGenres(text: String, expected: [Genre]) {
        #expect(Genre.all(in: text) == expected)
    }

    @Test(arguments: [
        ("TR | NETFLIX DİZİLERİ", [Platform.netflix]), ("Disney+ Filmleri", [.disney]), ("BLU TV", [.blutv]),
        ("Amazon Prime", [.prime]), ("TABİİ", [.tabii]), ("GAİN", [.gain]), ("Apple TV+", [.apple]), ("beIN CONNECT", [.bein]),
        ("Against the Odds", []), ("Korku Filmleri", []), ("Todd", []),
    ])
    func readsPlatforms(text: String, expected: [Platform]) {
        #expect(Platform.all(in: text) == expected)
    }

    @Test func platformIconsComeFromBothStores() async {
        struct Store: HTTPFetching {
            func data(for request: HTTPRequest) async throws -> Data {
                let id = request.url.absoluteString.hasSuffix("us") ? 376_510_438 : 363_590_051
                return Data(#"{"results":[{"trackId":\#(id),"artworkUrl512":"https://a.test/\#(id).jpg"},{"trackId":1}]}"#.utf8)
            }
        }
        let icons = await Platform.icons(http: Store())
        #expect(icons.mapValues(\.absoluteString) == ["Hulu": "https://a.test/376510438.jpg", "Netflix": "https://a.test/363590051.jpg"])
    }

    @Test func platformsGatherCategoriesOfFilmsOnly() {
        let categories = [MediaCategory(id: "a", name: "Netflix Filmleri"), MediaCategory(id: "b", name: "NETFLIX 4K"), MediaCategory(id: "c", name: "Korku")]
        let films = ["a", "b", "c"].map { MediaItem(id: $0, kind: .movie, name: $0, categoryID: $0) }
        let platforms = Catalog(categories: categories, items: films).platforms
        #expect(platforms.map(\.platform) == [.netflix])
        #expect(Set(platforms.flatMap(\.items).map(\.id)) == ["a", "b"])
        let channels = [MediaItem(id: "k", kind: .live, name: "K", categoryID: "a")]
        #expect(Catalog(categories: categories, items: channels).platforms.isEmpty)
    }

    @Test func genresComeFromItemThenCategory() {
        let catalog = Catalog(
            categories: [MediaCategory(id: "k", name: "Korku Filmleri"), MediaCategory(id: "n", name: "Netflix")],
            items: [
                MediaItem(id: "1", kind: .movie, name: "A", categoryID: "k"),
                MediaItem(id: "2", kind: .movie, name: "B", categoryID: "k", genres: [.comedy]),
                MediaItem(id: "3", kind: .movie, name: "C", categoryID: "n"),
            ])
        #expect(catalog.genres.map(\.genre) == [.horror, .comedy])
        #expect(catalog.genres.map { $0.items.map(\.id) } == [["1"], ["2"]])
    }

    @Test func blankSearchFindsNothing() {
        let item = MediaItem(id: "1", kind: .live, name: "A", categoryID: "x")
        #expect(Catalog(categories: [], items: [item]).search("  ").isEmpty)
    }

    @Test func flagsFormatsTheSystemPlayerCannotOpen() throws {
        #expect(PlaybackSupport.needsEmbeddedPlayer(try #require(URL(string: "http://x.test/1.MKV?a=b"))))
        #expect(!PlaybackSupport.needsEmbeddedPlayer(try #require(URL(string: "http://x.test/1.m3u8"))))
    }
}
