import StreamCore
import SwiftUI

/// Keşfet'ten açılan sayfalar. Aynı yığında değerle ve doğrudan ekranla açılan bağlantılar karışınca
/// iç sayfadaki satırlar açılmadığı için hepsi değerle açılır.
enum DiscoverPage: Hashable {
    case radio
    case films
    case openChannels
    case youTubeLive
    case officialChannels
    case cameras
    case onlyOnSite
    case cameraCountries
    case suggestions
    case stats
    case followed
    case guide
}

/// "Keşfet": kullanıcının platformları ile resmi ve ücretsiz yayınlar.
struct DiscoverView: View {
    @State private var opened: WebPage?
    @State private var newFilms = NewFilms.shared
    @State private var path: NavigationPath

    @Environment(\.dismiss) private var dismiss
    @AppStorage(MainTab.storageKey) private var savedTabs = ""
    private let showsOnlyCameras: Bool
    private let isWindow: Bool

    /// `showsOnlyCameras`, Kamera sekmesidir: aynı sayfalar, başında kameralar.
    /// `isWindow`, Ana sayfadan ayrı pencerede açılınca kapatma düğmesi ekler.
    init(path: NavigationPath = NavigationPath(), showsOnlyCameras: Bool = false, isWindow: Bool = false) {
        self.isWindow = isWindow
        self.showsOnlyCameras = showsOnlyCameras
        _path = State(initialValue: path)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                Group { if showsOnlyCameras { CameraMenu() } else { overview } }.weatherOnTop()
            }
            .toolbar {
                if isWindow {
                    ToolbarItem(placement: .cancellationAction) { Button("Kapat", systemImage: "xmark") { dismiss() } }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Tara", value: showsOnlyCameras ? Scan.cameras : .discover)
                }
            }
            .safeAreaInset(edge: .bottom) { RadioBar() }
            .navigationDestination(for: DiscoverPage.self) { page in
                switch page {
                case .radio: RadioView()
                case .suggestions: SuggestionsView()
                case .stats: WatchStatsView()
                case .followed: FollowedProgrammesView()
                case .guide: TVGuideView()
                case .films:
                    GroupPage(title: "Ücretsiz filmler") {
                        FreeMix(title: "Bugünün filmleri", cards: FreeCard.films)
                        RowGroup(title: "Türler") {
                            ForEach(FreeFilms.groups) { GroupRow(title: $0.genre, count: $0.films.count, value: $0) }
                        }
                    }
                case .openChannels:
                    GroupPage(
                        title: "Ücretsiz canlı TV",
                        note: "Kanallar yayıncının kendi adresinden açılır. Hesap eklemen gerekmez."
                    ) {
                        FreeMix(title: "Kanallarda ne var?", cards: FreeCard.openChannels, isLive: true)
                        RowGroup(title: "Kanallar") {
                            OpenChannelRows()
                            GroupRow(
                                title: "Yalnızca kendi sitesinde", count: FreeChannel.onlyOnSite.count,
                                value: DiscoverPage.onlyOnSite)
                        }
                    }
                case .youTubeLive:
                    GroupPage(
                        title: "YouTube canlı yayınları", note: "Yayınlar sahiplerinin kendi YouTube kanalından açılır."
                    ) {
                        FreeMix(title: "Şu an yayında", cards: FreeCard.live, isLive: true)
                        RowGroup(title: "Yayınlar") {
                            ForEach(WebVideoList.live.filter { !WebVideoList.cameras.contains($0) }) {
                                VideoListRow(list: $0)
                            }
                        }
                    }
                case .officialChannels:
                    GroupPage(title: "Resmi YouTube kanalları") {
                        RowGroup(title: "Kanallar") {
                            ForEach(OfficialChannel.all) { channel in
                                NavigationLink(value: channel) { RowLabel(title: channel.name) }
                            }
                        }
                    }
                case .cameras: CameraMenu()
                case .cameraCountries: CameraCountries()
                case .onlyOnSite:
                    PageList(title: "Yalnızca kendi sitesinde", pages: FreeChannel.onlyOnSite) { opened = WebPage(url: $0) }
                }
            }
            .navigationDestination(for: FreeFilms.Group.self) { group in
                FreeFilmsView(group: group)
            }
            .navigationDestination(for: CameraRegion.self) { TrafficCameraList(region: $0) }
            .navigationDestination(for: CameraProvince.self) { ProvinceCameras(province: $0) }
            .navigationDestination(for: OfficialChannel.self) { OfficialChannelView(channel: $0) }
            .mediaDestinations()
        }
        .fullScreenCover(item: $opened) { page in
            SafariView(url: page.url).ignoresSafeArea()
        }
    }
}

extension DiscoverView {
    private var overview: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                RowGroup(title: "Sana özel") {
                    row("Ne izlesem?", "sparkles.tv", .suggestions)
                    row("TV rehberi", "list.bullet.rectangle", .guide)
                    row("Takip ettiklerim", "bell.badge", .followed)
                    row("İzleme istatistiklerim", "chart.bar", .stats)
                }
                FreeMix(title: "Ücretsiz filmler", cards: FreeCard.films)
                if !newFilms.films.isEmpty { VideoShelf(list: newFilms.list) }
                RowGroup(title: "İzle") {
                    GroupRow(
                        title: "Ücretsiz filmler", symbol: "film",
                        count: Set(FreeFilms.groups.flatMap(\.films).map(\.id)).count, value: DiscoverPage.films)
                    row("Ücretsiz canlı TV", "tv", .openChannels)
                    row("YouTube canlı yayınları", "dot.radiowaves.left.and.right", .youTubeLive)
                    GroupRow(
                        title: "Resmi YouTube kanalları", symbol: "play.rectangle", count: OfficialChannel.all.count,
                        value: DiscoverPage.officialChannels)
                }
                // Alt çubukta sekmesi olan burada yinelenmez.
                let tabs = MainTab.tabs(from: savedTabs)
                if !tabs.contains(.radio) || !tabs.contains(.cameras) {
                    RowGroup(title: "Dinle ve gez") {
                        if !tabs.contains(.radio) { row("Radyo", "radio", .radio) }
                        if !tabs.contains(.cameras) { row("Kameralar", "video", .cameras) }
                    }
                }
                StreamingServices()
            }
            .padding(.vertical)
        }
        .navigationTitle("Keşfet")
    }

    private func row(_ title: String, _ symbol: String, _ page: DiscoverPage) -> some View {
        NavigationLink(value: page) { RowLabel(title: title, symbol: symbol) }
    }
}

/// Keşfet'in bir konusunun sayfası.
private struct GroupPage<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                content
                if let note {
                    Text(note).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 34)
                }
            }
            .padding(.vertical)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CameraMenu: View {
    var body: some View {
        GroupPage(
            title: "Kameralar",
            note: "Ülke kameraları yol idarelerinin kendi adresindendir: Caltrans, DelDOT, Iowa DOT, data.gov.hk, Vegagerðin, NZ Transport Agency. Powered by TfL Open Data."
        ) {
            FreeMix(title: "Kameralarda ne var?", cards: FreeCard.cameras, isLive: true)
            RowGroup(title: "Türkiye, illere göre") {
                ForEach(CameraProvince.all) { GroupRow(title: $0.name, count: $0.count, value: $0) }
            }
            RowGroup(title: "Yurt dışı") {
                ForEach(CameraRegion.allCases.filter { $0 != .turkey }) { region in
                    NavigationLink(value: region) { RowLabel(title: region.rawValue) }
                }
            }
            RowGroup(title: "Yurt dışı, YouTube'dan") {
                ForEach(WebVideoList.cameras.filter { $0 != WebVideoList.turkey }) { list in
                    let title = list.title.replacingOccurrences(of: "Kameralar: ", with: "").capitalizedFirst
                    if list.title == "Kameralar: diğer ülkeler" {
                        GroupRow(title: title, count: list.videos.count, value: DiscoverPage.cameraCountries)
                    } else {
                        GroupRow(title: title, count: list.videos.count, value: list)
                    }
                }
            }
        }
    }
}

/// Bir ilin kameraları. Dokununca uygulamanın içinde oynar.
private struct ProvinceCameras: View {
    let province: CameraProvince
    /// Görüntü vermeyen kameralar listeden çıkar.
    @State private var closed: Set<TrafficCamera.ID> = []
    private let http = URLSessionFetcher()

    var body: some View {
        let list = province.list
        List {
            ForEach(province.direct.filter { !closed.contains($0.id) }) { camera in
                if let stream = camera.stream {
                    NavigationLink(value: PlayRequest(title: camera.name, video: .direct(stream), camera: camera)) {
                        HStack(spacing: 12) {
                            Image(systemName: "video.fill").foregroundStyle(.secondary)
                                .frame(width: 112, height: 63)
                                .background(.fill.tertiary, in: .rect(cornerRadius: 8))
                                .accessibilityHidden(true)
                            Text(camera.name)
                        }
                    }
                    .task {
                        let isOnAir = await camera.isOnAir(http: http)
                        if !Task.isCancelled, !isOnAir { _ = withAnimation { closed.insert(camera.id) } }
                    }
                }
            }
            ForEach(list.videos) { video in
                NavigationLink(value: WatchRequest(video: video, list: list)) {
                    HStack(spacing: 12) {
                        WebPicture(url: video.picture).frame(width: 112).clipShape(.rect(cornerRadius: 8))
                        Text(video.name)
                    }
                }
                .videoPreview(video)
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if list.videos.isEmpty, closed.count == province.direct.count {
                ContentUnavailableView("Şu an açık kamera yok", systemImage: "video.slash")
            }
        }
        .navigationTitle(province.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension String {
    fileprivate var capitalizedFirst: String {
        prefix(1).uppercased(with: Locale(identifier: "tr_TR")) + dropFirst()
    }
}

/// Bir video listesine giden satır.
struct VideoListRow: View {
    let list: WebVideoList

    var body: some View {
        GroupRow(title: list.title, count: list.videos.count, value: list)
    }
}

private struct CameraCountries: View {
    @State private var query = ""

    private var countries: [WebVideoList] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return WebVideoList.camerasByCountry }
        return WebVideoList.camerasByCountry.filter { country in
            country.videos.contains { $0.name.localizedStandardContains(words) }
        }
    }

    var body: some View {
        List(countries) { country in
            NavigationLink(value: country) { CountRow(title: country.title, count: country.videos.count) }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Ülke veya şehir ara")
        .navigationTitle("Diğer ülkeler")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Resmi sayfalar. Uygulama içindeki tarayıcıda açılır.
private struct PageList: View {
    let title: String
    let pages: [FreeChannel]
    let open: (URL) -> Void

    var body: some View {
        List(pages) { page in
            Button(page.name) { open(page.page) }.foregroundStyle(.primary)
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Uygulama içinde açılan ücretsiz yayınlar.
struct VideoShelf: View {
    private static let limit = 20
    let list: WebVideoList

    var body: some View {
        Shelf(title: list.title) {
            if list.videos.count > Self.limit {
                NavigationLink("Tümü (\(list.videos.count))", value: list)
            }
        } content: {
            ForEach(list.videos.prefix(Self.limit)) { video in
                NavigationLink(value: WatchRequest(video: video, list: list)) {
                    VStack(alignment: .leading, spacing: 4) {
                        WebPicture(url: video.picture).cardShape()
                        Text(video.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    }
                    .frame(width: 200)
                }
                .buttonStyle(.card)
                .videoPreview(video)
            }
        }
    }
}

/// Uzun listelerin tamamı, adla aranabilir.
struct VideoListView: View {
    let list: WebVideoList
    @State private var query = ""

    private var videos: [WebVideo] {
        let words = query.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? list.videos : list.videos.filter { $0.name.localizedStandardContains(words) }
    }

    var body: some View {
        List {
            if query.isEmpty { FreeMixRow(title: list.isLive ? "Şu an yayında" : "Göz at", cards: FreeCard.cards(list), isLive: list.isLive) }
            ForEach(videos) { video in
                NavigationLink(value: WatchRequest(video: video, list: list)) {
                    HStack(spacing: 12) {
                        WebPicture(url: video.picture).frame(width: 112).clipShape(.rect(cornerRadius: 8))
                        Text(video.name)
                    }
                }
                .videoPreview(video)
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: list.isLive ? "Kanal, ülke veya şehir ara" : "Ara")
        .navigationTitle(list.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Canlı sekmesinin başı: kanallarda şu an oynayan filmler.
struct OnAirFilms: View {
    /// Ana sayfada kapalı: iki sekme aynı anda hesabın bağlantısını kullanmasın.
    private let allowsPreview: Bool
    @Environment(AppModel.self) private var model
    @State private var films: [FilmOnAir] = []
    /// Ortadaki kart. Yalnızca onun kanalı sessizce oynar.
    @State private var centered: String?
    /// Kanal açılırken ön izleme bağlantıyı bırakır, tek bağlantılı hesaplar yoksa kanalı açamaz.
    @State private var isOpening = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabVisible) private var isTabVisible
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(OnAirFilms.previewKey) private var showsPreview = true

    static let previewKey = "canliOnIzleme"

    init(allowsPreview: Bool = true) {
        self.allowsPreview = allowsPreview
    }

    /// Liste yenilenince ortadaki kart listeden çıkmış olabilir, o zaman baştaki oynar.
    private func preview(_ channel: MediaItem, id: String, in ids: [String]) -> MediaItem? {
        let playing = centered.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
        guard allowsPreview, showsPreview, playing == id, !isOpening, isTabVisible, !radio.isOn, scenePhase == .active else { return nil }
        return channel
    }

    var body: some View {
        Group {
            if !films.isEmpty {
                section("Şu an oynayan filmler") {
                    ForEach(films.prefix(15)) { film in
                        NavigationLink(value: film.channel) {
                            BigCard(
                                picture: film.info?.backgroundURL, title: film.info?.name ?? film.programme.title,
                                facts: facts(film), info: film.info,
                                live: preview(film.channel, id: film.id, in: films.prefix(15).map(\.id)))
                        }
                        .modifier(BigCardFrame())
                    }
                }
            } else {
                // `task` bağlanacak bir görünüm ister.
                Color.clear.frame(height: 0)
            }
        }
        .onAppear { isOpening = false }
        .onReceive(NotificationCenter.default.publisher(for: .channelWillOpen)) { _ in isOpening = true }
        .task(id: model.isLoading(.live)) {
            while !Task.isCancelled {
                let found = await model.filmsOnAir()
                if !Task.isCancelled { films = found }
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
    }

    private func section<Cards: View>(_ title: String, @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader).padding(.horizontal)
            BigCards(content: cards).scrollPosition(id: $centered)
        }
    }

    private func facts(_ film: FilmOnAir) -> String {
        let end = film.programme.end.formatted(date: .omitted, time: .shortened)
        return "\(film.channel.name) · bitiş \(end)"
    }
}

struct BigCards<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) { content }
                .scrollTargetLayout()
                .padding(.horizontal)
        }
        .scrollClipDisabled()
        .scrollTargetBehavior(.viewAligned)
    }
}

struct BigCardFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .buttonStyle(.card)
            .containerRelativeFrame(.horizontal) { width, _ in min(width - 48, 520) }
            // Yandaki kartlar geride durur, ortaya geldikçe büyür.
            .scrollTransition(.interactive, axis: .horizontal) { card, phase in
                card.scaleEffect(phase.isIdentity ? 1 : 0.93).opacity(phase.isIdentity ? 1 : 0.7)
            }
    }
}

/// Kanalın logosu, adı ve hangi hesaptan geldiği.
struct ChannelBigCard: View {
    @Environment(AppModel.self) private var model
    let channel: MediaItem
    let live: MediaItem?
    var showsProgramme = false
    @State private var programme: Programme?

    var body: some View {
        Color(.secondarySystemGroupedBackground)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                Artwork(item: channel).frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 18)).padding(.bottom, 44)
            }
            .overlay { LiveBackdrop(channel: live) }
            .overlay(alignment: .bottom) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.name).font(.headline).lineLimit(1)
                        if let programme { Text(programme.title).font(.subheadline).lineLimit(1) }
                        if showsProgramme {
                            PlayingSourceLabel(item: channel)
                        } else if let source = model.sourceName(of: channel) {
                            Text(source).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    // Durdur düğmesinin yeri. Düğme, bağlantının dışında kalsın diye kartın üstüne konur.
                    if showsProgramme { Color.clear.frame(width: StopButton.size + 8, height: 1) }
                    PlayBadge()
                }
                .foregroundStyle(live == nil ? Color.primary : .white)
                .padding()
            }
            .cardShape(26)
            .task(id: channel.id) {
                programme = nil
                guard showsProgramme, (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                let found = await model.programmes(for: channel).first { $0.start <= .now && .now < $0.end }
                if !Task.isCancelled { programme = found }
            }
    }
}

/// Kartın arkasında oynayan kanal. Üstündeki yazı okunsun diye altı kararır.
struct LiveBackdrop: View {
    @AppStorage(PreviewSound.key) private var hasSound = PreviewSound.isOnAtFirst
    let channel: MediaItem?

    var body: some View {
        if let channel {
            SilentChannel(item: channel, delay: .milliseconds(300), hasSound: hasSound)
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                }
                .id("\(channel.id)-\(hasSound)")
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct BigCard: View {
    let picture: URL?
    let title: String
    let facts: String
    var info: TitleInfo?
    var live: MediaItem?

    var body: some View {
        WebPicture(url: picture)
            .overlay { LiveBackdrop(channel: live) }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.95)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.title3.bold()).lineLimit(2)
                        RatingLabel(info: info)
                        Text(facts).font(.caption).opacity(0.85).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer()
                    PlayBadge()
                }
                .foregroundStyle(.white)
                .padding()
            }
            .cardShape(26)
    }
}

private struct FilmCard: View {
    let film: FreeFilm
    let list: WebVideoList

    var body: some View {
        NavigationLink(value: WatchRequest(video: film.video, list: list)) {
            VStack(alignment: .leading, spacing: 4) {
                WebPicture(url: film.poster).cardShape()
                Text(film.title).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(film.facts).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.card)
        .videoPreview(film.video)
    }
}

/// YouTube'daki yatay görsel.
struct WebPicture: View {
    let url: URL?

    var body: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle().fill(.fill.tertiary)
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

extension FreeFilm {
    fileprivate var facts: String { "\(minutes) dk · \(owner)" }
}

struct FreeFilmsView: View {
    let group: FreeFilms.Group

    var body: some View {
        ScrollView {
            FreeMix(title: "Göz at", cards: group.films.map { FreeCard($0) }).padding(.top)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .top)], spacing: 18) {
                ForEach(group.films) { FilmCard(film: $0, list: group.list) }
            }
            .padding()
        }
        .navigationTitle(group.genre)
        .navigationBarTitleDisplayMode(.inline)
    }
}
