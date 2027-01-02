#if DEBUG
import StreamCore
import SwiftUI

/// Ekran görüntüsü için hazır içerik. Yayımlanan sürüme girmez.
/// Örnek: `xcrun simctl launch booted com.olcayaksoy01.OlcStream -ekran canli`
enum Demo {
    static var requestedScreen: String? {
        UserDefaults.standard.string(forKey: "ekran")
    }

    /// Apple'ın herkese açık HLS deneme yayını.
    static let testStream = URL(
        string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8")!
}

/// Radyo sekmesinde tarama açıkken alttaki çubuk.
private struct RadioScanDemo: View {
    @Environment(RadioPlayer.self) private var radio

    var body: some View {
        RootView(tab: .radio).task {
            let stations = (try? await RadioDirectory(http: URLSessionFetcher()).stations(in: "TR")) ?? []
            radio.scan(Array(stations.prefix(10)))
        }
    }
}

struct DemoRoot: View {
    let screen: String
    @State private var model = AppModel(
        http: DemoServer(), secrets: DemoSecrets(),
        store: LibraryStore(folder: .temporaryDirectory.appending(path: UUID().uuidString)))
    @State private var weather = WeatherModel(
        fixed: Weather(temperature: 12, code: 2, isDay: false), city: "İstanbul", http: DemoServer())
    @State private var isReady = false
    @State private var backupCheck = ""

    var body: some View {
        Group {
            if isReady { content } else { ProgressView() }
        }
        .environment(model)
        .environment(weather)
        .task {
            if screen.hasPrefix("kanal") {
                // Oynatma ekranı için bütün kanalları Apple'ın deneme yayınına bakan bir M3U listesi.
                // "kanal-karisik-vlc" iPhone'un oynatıcısının açamadığı yayında ön izlemenin VLC'ye geçişini dener.
                let stream = screen == "kanal-karisik-vlc" ? "http://127.0.0.1:8765/4k-hevc.m3u8" : Demo.testStream.absoluteString
                let channels = (1...30).map {
                    "#EXTINF:-1 group-title=\"Ulusal\",Örnek Kanal \($0)\n\(stream)"
                }
                try? await model.addPlaylistFile(
                    Data((["#EXTM3U"] + channels).joined(separator: "\n").utf8), name: "Deneme listesi")
            } else if screen != "bos" {
                for name in ["Ev", "Yazlık"] {
                    if let account = try? XtreamAccount(
                        server: "https://ornek.test", username: "deneme", password: "deneme")
                    {
                        try? await model.addAccount(account, name: name)
                    }
                }
                for kind in MediaKind.allCases {
                    await model.load(kind)
                    model.catalog(of: kind)?.sections.first?.items.prefix(2).forEach(model.toggleFavorite)
                }
            }
            await model.load(.live)
            if screen == "yedek" { backupCheck = await checkBackup() }
            isReady = true
        }
    }

    /// Şifrele, yanlış parolayla dene, doğru parolayla aç.
    private func checkBackup() async -> String {
        do {
            let original = try model.makeBackup()
            let data = try await BackupCipher.seal(original, password: "deneme-parola")
            if (try? await BackupCipher.open(data, password: "yanlis-parola")) != nil { return "HATA: yanlış parola açtı" }
            let opened = try await BackupCipher.open(data, password: "deneme-parola")
            let matches = opened.entries.map(\.source) == original.entries.map(\.source)
                && opened.entries.map(\.secret) == original.entries.map(\.secret)
                && opened.favorites == original.favorites
            return matches ? "Yedek denemesi: tamam" : "HATA: içerik farklı"
        } catch {
            return "HATA: \(error)"
        }
    }

    private static let sampleTitle = try! JSONDecoder().decode(
        TitleInfo.self,
        from: Data(#"{"id":"tt0133093","kind":"movie","name":"The Matrix","year":1999,"genres":[],"cast":[]}"#.utf8))

    @ViewBuilder
    private var content: some View {
        switch screen {
        case "canli": RootView(tab: .live)
        case "film": RootView(tab: .movie)
        case "dizi": RootView(tab: .series)
        case "ucretsiz": RootView(tab: .discover)
        case "ucretsiz-tv": NavigationStack { VideoScreen(request: PlayRequest(title: "DW English", video: .direct(OpenChannelGroup.world.channels[7].stream))) }
        case "kamera-sekme": RootView(tab: .cameras)
        case "radyo-sekme": RootView(tab: .radio)
        case "radyo-tara": RadioScanDemo()
        case "kanal-karisik", "kanal-karisik-vlc": RootView(tab: .live)
        case "ana": RootView(tab: .home)
        case "hava": WeatherView()
        case "gokyuzu": SkyBackground(picture: UserDefaults.standard.string(forKey: "gokyuzu")).ignoresSafeArea()
        case "hava-sehirler": NavigationStack { WeatherPlacesView() }
        case "hava-kartlar": WeatherCardsDemo()
        case "hava-ay": NavigationStack { MoonView(spot: .init(latitude: 41, longitude: 29), timeZone: .current) }
        case "hava-cizgi": NavigationStack { WeatherChartView(latitude: 41, longitude: 29, measure: .temperature) }
        case "hava-radar": NavigationStack { RadarView(latitude: 41, longitude: 29) }
        case "hava-aylik": NavigationStack { ClimateView(latitude: 41, longitude: 29) }
        case "hava-karsilastir":
            NavigationStack {
                ClimateView(latitude: 41, longitude: 29, comparesAtFirst: .init(name: "Berlin", latitude: 52.52, longitude: 13.4))
            }
        case "hava-ayar": NavigationStack { WeatherSettingsView() }
        case "hava-anahtar": NavigationStack { WeatherKeysView() }
        case "spor":
            RootView(tab: .sports).task {
                let teams = (try? await SportsDirectory(http: URLSessionFetcher()).teams(named: "Galatasaray")) ?? []
                if let team = teams.first, !SportsModel.shared.isFavorite(team) { SportsModel.shared.toggle(team) }
            }
        case "spor-mac": NavigationStack { DemoMatch(isCenter: false).sportsDestinations().mediaDestinations() }
        case "spor-merkez": NavigationStack { DemoMatch(isCenter: true).sportsDestinations().mediaDestinations() }
        case "spor-takim": NavigationStack { TeamPicker() }
        case "bildirimler": NavigationStack { NotificationSettingsView() }
        case "yol-kameralari": NavigationStack { TrafficCameraList(region: .turkey) }
        case "radyo": NavigationStack { RadioView().mediaDestinations() }
        case "radyo-tur":
            let path: NavigationPath = {
                var path = NavigationPath([DiscoverPage.radio])
                path.append(RadioGenre.general[0])
                return path
            }()
            DiscoverView(path: path)
        case "resmi-kanal": NavigationStack { OfficialChannelView(channel: OfficialChannel.all[0]).mediaDestinations() }
        case "acilis": FamilyScene(sky: .rain, isDay: false, icon: .blue, time: 2.6).ignoresSafeArea()
        case "acilis-gunes": FamilyScene(sky: .clear, isDay: true, icon: .blue, time: 2.2, programme: .film).ignoresSafeArea()
        case "acilis-gece": FamilyScene(sky: .clear, isDay: false, icon: .blue, time: 2.25, programme: .space).ignoresSafeArea()
        case "acilis-film":
            FamilyScene(
                sky: .rain, isDay: true, icon: .blue, time: 2.4, programme: .newFilm,
                newFilm: OpeningFilm(name: "Yeni Eklenen Örnek Film", poster: Image(AppColor.purple.picture), ratio: 0.67,
                    scenes: [AppColor.blue, .purple].map { .init(picture: Image($0.picture), ratio: 1) })
            ).ignoresSafeArea()
        case "acilis-konser": FamilyScene(sky: .leaves, isDay: true, icon: .blue, time: 2.5, programme: .concert).ignoresSafeArea()
        case "acilis-kar": FamilyScene(sky: .snow, isDay: true, icon: .blue, time: 2.3, programme: .cartoon).ignoresSafeArea()
        case "acilis-bulut": FamilyScene(sky: .cloudy, isDay: true, icon: .blue, time: 2.15, programme: .dolphin).ignoresSafeArea()
        case "ne-izlesem": NavigationStack { SuggestionsView().mediaDestinations() }
        case "takip": NavigationStack { FollowedProgrammesView().mediaDestinations() }
        case "istatistik": NavigationStack { WatchStatsView() }.onAppear { WatchCounter.shared.show(.sample) }
        case "durdurunca": PauseInfo(about: PlayingTitle(title: "Film", episode: "Sezon 1, Bölüm 2", info: Self.sampleTitle)).background(.gray)
        case "oynatici-ayar":
            PlayerSettingsView(
                about: PlayingTitle(title: "Film", info: Self.sampleTitle), subtitles: OnlineSubtitles(), embedded: nil,
                badges: ["4K", "HDR10", "Dolby Atmos"], choices: [], stream: .constant(nil), speed: .constant(1))
        case "akilli-liste": SmartListEditor(list: SmartList(name: "8 puan ve üstü", kind: .movie), isNew: true)
        case "listeler": NavigationStack { ListSettingsView() }
        case "akis-ulke": NavigationStack { GuideCountryPage() }
        case "pcloud": NavigationStack { PCloudView() }
        case "ligler": NavigationStack { LeaguePicker() }
        case "kelimeler": NavigationStack { HiddenWordsView() }
        case "profiller": NavigationStack { ProfilesView() }
        case "profil-sec": ProfileChooser()
        case "takvim": NavigationStack { CalendarView() }
        case "favoriler": NavigationStack { CollectionView() }
        case "ucretsiz-film": NavigationStack { FreeFilmsView(group: FreeFilms.groups[0]) }
        case "youtube": NavigationStack { WatchView(request: WatchRequest(video: WebVideoList.live[0].videos[0], list: WebVideoList.live[0])) }
        case "yedek": NavigationStack { BackupView().safeAreaInset(edge: .bottom) { Text(backupCheck) } }
        case "ekle": AddSourceView()
        case "film-bilgisi": NavigationStack { TitleView(title: Self.sampleTitle).mediaDestinations() }
        case "film-detay":
            NavigationStack {
                if let film = model.catalog(of: .movie)?.search("Titanic").first { MovieView(item: film).mediaDestinations() }
            }
        case "oyuncu": NavigationStack { ActorView(actor: Performer(name: "Kate Winslet")).mediaDestinations() }
        case "sirala":
            if let catalog = model.catalog(of: .movie) { ArrangeView(kind: .movie, catalog: catalog, model: model) }
        case "hesaplar": AccountsView()
        case "hesap-listesi": NavigationStack { AccountListView() }
        case "kesfet-tv": DiscoverView(path: NavigationPath([DiscoverPage.openChannels]))
        case "kesfet-kamera": DiscoverView(path: NavigationPath([DiscoverPage.cameras]))
        case "hesap": NavigationStack { if let source = model.sources.first { AccountDetailView(id: source.id) } }
        case "gorunum": NavigationStack { AppearanceView() }
        case "simgeler": NavigationStack { AppIconView() }
        case "kategoriler": NavigationStack { CategorySettingsView() }
        case "cocuk-ayar": NavigationStack { ChildModeSettings() }
        case "cocuk":
            ChildModeView().onAppear {
                for kind in MediaKind.allCases {
                    model.setChildCategories(Set(model.allCategories(of: kind).prefix(2).map(\.id)), in: kind)
                }
            }
        case "tv-rehberi": DiscoverView(path: NavigationPath([DiscoverPage.guide]))
        case "ana-ayar": NavigationStack { HomeSettingsView() }
        case "kanal-coklu": detail(.live) { MultiScreenView(channels: Array($0.items.prefix(4))) }
        case "sekmeler": NavigationStack { TabBarSettings() }
        case "eklentiler": NavigationStack { AddonsView() }
        case "kategori": detail(.live) { CategoryView(title: $0.category.name, items: $0.items.filter { $0.name.hasSuffix("1") }) }
        case "afisler": detail { CategoryView(title: $0.category.name, items: $0.items) }
        case "dizi-detay": detail(.series) { SeriesView(item: $0.items[0]) }
        case "kanal-onizleme":
            if let channel = model.catalog(of: .live)?.sections.first?.items.first {
                SeparateWindow(content: ChannelPreview(item: channel).environment(model))
            }
        case "kanal", "kanal-tam":
            NavigationStack {
                if let channel = model.catalog(of: .live)?.sections.first?.items.dropFirst(3).first {
                    LivePlayerView(item: channel)
                }
            }
            .onAppear { if screen == "kanal-tam" { LivePlayerView.rotate(to: .landscape) } }
        // Derleme makinesindeki küçük sunucudan 4K HEVC. İlki seçilen gömülü oynatıcıyı, ikincisi iPhone'un oynatıcısından VLC'ye geçişi dener.
        case "altyazi": NavigationStack { SubtitleSettingsView() }
        case "ayarlar": NavigationStack { LiveSettingsView() }
        case "bilgi-cubugu": NavigationStack { InfoBarStylePage() }
        case "vlc", "ksplayer", "mdk", "mpv", "aether": NavigationStack { VideoScreen(request: PlayRequest(title: "4K film denemesi", video: .direct(URL(string: "http://127.0.0.1:8765/\(UserDefaults.standard.bool(forKey: "kucukPencere") ? "kucuk-pencere" : "4k-hevc").ts")!))) }
        case "vlc-kanal":
            NavigationStack {
                LivePlayerView(
                    item: MediaItem(
                        id: "4k", kind: .live, name: "Deneme 4K", categoryID: "4k",
                        directURL: URL(string: "http://127.0.0.1:8765/4k-hevc.m3u8")))
            }
        case "oynat": NavigationStack { VideoScreen(request: PlayRequest(title: "Deneme yayını", video: .direct(Demo.testStream))) }
        default: RootView()
        }
    }

    private func detail(
        _ kind: MediaKind = .movie, @ViewBuilder view: (Catalog.Section) -> some View
    ) -> some View {
        NavigationStack {
            if let section = model.catalog(of: kind)?.sections.first {
                view(section).mediaDestinations()
            }
        }
    }
}

private struct DemoServer: HTTPFetching {
    func data(for request: HTTPRequest) async throws -> Data {
        // Ana sayfa gerçek tanıtım kataloğuyla görüntülenir.
        if request.url.host()?.hasSuffix("strem.io") == true { return try await URLSessionFetcher().data(for: request) }
        let query = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch query.first(where: { $0.name == "action" })?.value {
        case nil:
            return Data(#"{"user_info":{"auth":1,"status":"Active","exp_date":"1830000000","active_cons":"0","max_connections":"2"}}"#.utf8)
        case "get_live_categories":
            return categories(["TR | Ulusal", "TR | Haber", "TR | Spor", "Bein Sports", "Çocuk"])
        case "get_vod_categories":
            return categories(["Netflix Filmleri", "Korku Filmleri", "Komedi | Disney+"])
        case "get_series_categories":
            return categories(["Netflix Dizileri", "Belgesel diziler"])
        case "get_live_streams":
            return items("stream_id", (1...60).map { $0 > 56 ? "Sinema \($0 - 56)" : "Örnek Kanal \($0)" }, categoryCount: 5)
        case "get_short_epg":
            let films = ["The Matrix", "The Godfather", "Gladiator (2000)", "Örnek Film"]
            let id = query.first { $0.name == "stream_id" }?.value.flatMap(Int.init) ?? 0
            let now = Int(Date.now.timeIntervalSince1970)
            return Data(
                #"{"epg_listings":[{"title":"\#(films[id % films.count])","start_timestamp":"\#(now - 1800)","stop_timestamp":"\#(now + 5400)"}]}"#.utf8)
        case "get_vod_streams":
            return items("stream_id", (1...36).map { "\(Self.titles[$0 % Self.titles.count]) \($0)" } + ["Titanic (1997)", "Titanic", "Titanik (1997)", "The Reader (2008)"], categoryCount: 3)
        case "get_vod_info":
            return Data(#"{"info":{"plot":"Zengin bir genç kız ile yoksul bir ressam, batmaz denilen gemide tanışır.","cast":"Leonardo DiCaprio, Kate Winslet, Billy Zane, Kathy Bates, Frances Fisher","director":"James Cameron","genre":"Dram"}}"#.utf8)
        case "get_series":
            return items("series_id", (1...20).map { "\(Self.titles[$0 % Self.titles.count]) \($0)" }, categoryCount: 2)
        case "get_series_info":
            let episodes = (1...8).map { #"{"id":\#($0),"episode_num":\#($0),"title":"\#($0). bölüm","info":{"duration":"00:42:00"}}"# }
                .joined(separator: ",")
            return Data(#"{"info":{"plot":"Örnek dizi açıklaması.","genre":"Dram"},"episodes":{"1":[\#(episodes)],"2":[\#(episodes)]}}"#.utf8)
        default:
            return Data("{}".utf8)
        }
    }

    /// Afişli görünüm gerçek görsellerle denetlenir.
    private static let posters = ["tt0133093", "tt0068646", "tt0172495", "tt1375666", "tt0816692", "tt0468569", "tt0120737"]
        .map { "https://images.metahub.space/poster/medium/\($0)/img" }
    private static let titles = ["Mavi Deniz", "Uzak Yol", "Kış Bahçesi", "Son Durak", "Rüzgâr", "Eski Şehir"]

    private func categories(_ names: [String]) -> Data {
        json(names.enumerated().map { ["category_id": "\($0.offset)", "category_name": $0.element] })
    }

    private func items(_ idKey: String, _ names: [String], categoryCount: Int) -> Data {
        let isLive = categoryCount == 5
        return json(names.enumerated().map { offset, name in
            var row = [
                idKey: "\(offset + 1)", "name": name, "category_id": "\(offset % categoryCount)",
                "added": "\(1_766_000_000 + offset)",
            ]
            if !isLive { row["stream_icon"] = Self.posters[offset % Self.posters.count] }
            return row
        })
    }

    private func json(_ value: [[String: String]]) -> Data {
        (try? JSONEncoder().encode(value)) ?? Data()
    }
}

private final class DemoSecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: SourceSecret] = [:]

    func secret(for id: UUID) -> SourceSecret? { lock.withLock { values[id] } }
    func save(_ secret: SourceSecret, for id: UUID) { lock.withLock { values[id] = secret } }
    func delete(id: UUID) { lock.withLock { values[id] = nil } }
    func deleteAll() { lock.withLock { values = [:] } }
}

/// Basılı tutma ön izlemesi gibi, ekranın ortamını almadan kurulan görünüm.
private struct SeparateWindow<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> UIHostingController<Content> { UIHostingController(rootView: content) }
    func updateUIViewController(_ controller: UIHostingController<Content>, context: Context) {}
}
extension WatchStats {
    /// Ekran görüntüsü için uydurulmuş izleme.
    fileprivate static var sample: WatchStats {
        var stats = WatchStats()
        for day in 0..<24 where day % 5 != 3 {
            let date = Date.now.addingTimeInterval(Double(-day * 86_400))
            stats.add(Double(1200 + day * 130), kind: .live, name: "Deneme kanalı", at: date)
            stats.add(Double(day % 3) * 2600, kind: .movie, name: "Deneme filmi \(day % 4)", at: date)
            stats.add(Double(day % 4) * 1500, kind: .series, name: "Deneme dizisi", at: date.addingTimeInterval(-9000))
        }
        return stats
    }
}

/// Spor kaynağından gelen ilk maçın sayfası.
private struct DemoMatch: View {
    let isCenter: Bool
    @State private var sports = SportsModel.shared

    var body: some View {
        Group {
            if let match = (sports.playing + sports.upcoming).first {
                if isCenter { MatchCenterView(match: match) } else { MatchView(match: match) }
            }
        }
        .task { await sports.refresh() }
    }
}

private struct WeatherCardsDemo: View {
    @State private var details: WeatherDetails?

    var body: some View {
        List { if let details { WeatherCards(details: details, spot: .init(latitude: 41, longitude: 29)) } }
            .task { details = try? await WeatherDetails.load(latitude: 41, longitude: 29, http: URLSessionFetcher()) }
    }
}
#endif
