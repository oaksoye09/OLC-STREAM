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
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Kapat"), systemImage: "xmark") { dismiss() } }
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
                    GroupPage(title: tr("Ücretsiz filmler")) {
                        FreeMix(title: tr("Bugünün filmleri"), cards: FreeCard.films)
                        RowGroup(title: tr("Türler")) {
                            ForEach(FreeFilms.groups) { GroupRow(title: translated($0.genre), count: $0.films.count, value: $0) }
                        }
                    }
                case .openChannels:
                    GroupPage(
                        title: tr("Ücretsiz canlı TV"),
                        note: tr("Kanallar yayıncının kendi adresinden açılır. Hesap eklemen gerekmez.")
                    ) {
                        FreeMix(title: tr("Kanallarda ne var?"), cards: FreeCard.openChannels, isLive: true)
                        RowGroup(title: tr("Kanallar")) {
                            OpenChannelRows()
                            GroupRow(
                                title: tr("Yalnızca kendi sitesinde"), count: FreeChannel.onlyOnSite.count,
                                value: DiscoverPage.onlyOnSite)
                        }
                    }
                case .youTubeLive:
                    GroupPage(
                        title: tr("YouTube canlı yayınları"), note: tr("Yayınlar sahiplerinin kendi YouTube kanalından açılır.")
                    ) {
                        FreeMix(title: tr("Şu an yayında"), cards: FreeCard.live, isLive: true)
                        RowGroup(title: tr("Yayınlar")) {
                            ForEach(WebVideoList.live.filter { !WebVideoList.cameras.contains($0) }) {
                                VideoListRow(list: $0)
                            }
                        }
                    }
                case .officialChannels:
                    GroupPage(title: tr("Resmi YouTube kanalları")) {
                        RowGroup(title: tr("Kanallar")) {
                            ForEach(OfficialChannel.all) { channel in
                                NavigationLink(value: channel) { RowLabel(title: channel.name) }
                            }
                        }
                    }
                case .cameras: CameraMenu()
                case .cameraCountries: CameraCountries()
                case .onlyOnSite:
                    PageList(title: tr("Yalnızca kendi sitesinde"), pages: FreeChannel.onlyOnSite) { opened = WebPage(url: $0) }
                }
            }
            .navigationDestination(for: FreeFilms.Group.self) { group in
                FreeFilmsView(group: group)
            }
            .navigationDestination(for: CameraRegion.self) { TrafficCameraList(region: $0) }
            .navigationDestination(for: AccountCameras.self) { AccountCameraList(category: $0) }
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
                RowGroup(title: tr("Sana özel")) {
                    row(tr("Ne izlesem?"), "sparkles.tv", .suggestions)
                    row(tr("TV rehberi"), "list.bullet.rectangle", .guide)
                    row(tr("Takip ettiklerim"), "bell.badge", .followed)
                    row(tr("İzleme istatistiklerim"), "chart.bar", .stats)
                }
                FreeMix(title: tr("Ücretsiz filmler"), cards: FreeCard.films)
                if !newFilms.films.isEmpty { VideoShelf(list: newFilms.list) }
                RowGroup(title: tr("İzle")) {
                    GroupRow(
                        title: tr("Ücretsiz filmler"), symbol: "film",
                        count: Set(FreeFilms.groups.flatMap(\.films).map(\.id)).count, value: DiscoverPage.films)
                    row(tr("Ücretsiz canlı TV"), "tv", .openChannels)
                    row(tr("YouTube canlı yayınları"), "dot.radiowaves.left.and.right", .youTubeLive)
                    GroupRow(
                        title: tr("Resmi YouTube kanalları"), symbol: "play.rectangle", count: OfficialChannel.all.count,
                        value: DiscoverPage.officialChannels)
                }
                // Alt çubukta sekmesi olan burada yinelenmez.
                let tabs = MainTab.tabs(from: savedTabs)
                if !tabs.contains(.radio) || !tabs.contains(.cameras) {
                    RowGroup(title: tr("Dinle ve gez")) {
                        if !tabs.contains(.radio) { row(tr("Radyo"), "radio", .radio) }
                        if !tabs.contains(.cameras) { row(tr("Kameralar"), "video", .cameras) }
                    }
                }
                StreamingServices()
            }
            .padding(.vertical)
        }
        .navigationTitle(tr("Keşfet"))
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

/// Hesaplardaki bir kamera kategorisi.
private struct AccountCameras: Hashable {
    let id: String
}

/// Kamera kategorisinin kanalları. Dokunulan, listenin üstünde oynar.
private struct AccountCameraList: View {
    @Environment(AppModel.self) private var model
    let category: AccountCameras

    var body: some View {
        if let section = model.catalog(of: .live)?.section(id: category.id) {
            CategoryView(title: section.category.shownName, items: section.items)
        } else {
            ContentUnavailableView(tr("Kamera bulunamadı"), systemImage: "video.slash")
        }
    }
}

private struct CameraMenu: View {
    @Environment(AppModel.self) private var model

    private var accounts: [Catalog.Section] {
        (model.catalog(of: .live)?.sections ?? []).filter(\.category.isForCameras)
    }

    var body: some View {
        GroupPage(
            title: tr("Kameralar"),
            note: tr("Ülke kameraları yol idarelerinin kendi adresindendir: Caltrans, DelDOT, Iowa DOT, data.gov.hk, Vegagerðin, NZ Transport Agency. Powered by TfL Open Data.")
        ) {
            FreeMix(title: tr("Kameralarda ne var?"), cards: FreeCard.cameras, isLive: true)
            if !accounts.isEmpty {
                RowGroup(title: tr("IPTV kameraları")) {
                    ForEach(accounts) {
                        GroupRow(title: $0.category.shownName, count: $0.items.count, value: AccountCameras(id: $0.id))
                    }
                }
            }
            RowGroup(title: tr("Türkiye, illere göre")) {
                ForEach(CameraProvince.all) { GroupRow(title: $0.name, count: $0.count, value: $0) }
            }
            RowGroup(title: tr("Yurt dışı")) {
                ForEach(CameraRegion.allCases.filter { $0 != .turkey }) { region in
                    NavigationLink(value: region) { RowLabel(title: region.shownValue) }
                }
            }
            RowGroup(title: tr("Yurt dışı, YouTube'dan")) {
                ForEach(WebVideoList.cameras.filter { $0 != WebVideoList.turkey }) { list in
                    let title = translated(list.title.replacingOccurrences(of: "Kameralar: ", with: "").capitalizedFirst)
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
                ContentUnavailableView(tr("Şu an açık kamera yok"), systemImage: "video.slash")
            }
        }
        .navigationTitle(province.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension String {
    fileprivate var capitalizedFirst: String {
        prefix(1).uppercased(with: AppLanguage.locale) + dropFirst()
    }
}

/// Bir video listesine giden satır.
struct VideoListRow: View {
    let list: WebVideoList

    var body: some View {
        GroupRow(title: translated(list.title), count: list.videos.count, value: list)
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
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Ülke veya şehir ara"))
        .navigationTitle(tr("Diğer ülkeler"))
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
        Shelf(title: translated(list.title)) {
            if list.videos.count > Self.limit {
                NavigationLink(tr("Tümü (\(list.videos.count))"), value: list)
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
            if query.isEmpty { FreeMixRow(title: list.isLive ? tr("Şu an yayında") : tr("Göz at"), cards: FreeCard.cards(list), isLive: list.isLive) }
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
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: list.isLive ? tr("Kanal, ülke veya şehir ara") : tr("Ara"))
        .navigationTitle(translated(list.title))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Şu an film oynatan kanallar. Dokunulan kanal Canlı'nın üstündeki ekranda açılır, liste altında kalır.
struct OnAirFilms: View {
    static let previewKey = "canliOnIzleme"

    @Environment(AppModel.self) private var model
    @State private var films: [FilmOnAir] = []
    @State private var allDay: [MediaItem] = []
    @State private var hasLoaded = false

    var body: some View {
        let playing = Set(films.map(\.channel.id))
        let others = allDay.filter { !playing.contains($0.id) }
        List {
            if !films.isEmpty {
                Section(tr("Yayın akışına göre")) { ChannelCards(channels: films.map(\.channel), details: details) }
            }
            if !others.isEmpty {
                Section {
                    ChannelCards(channels: others)
                } header: {
                    HStack {
                        Text(tr("Bütün gün film ve dizi"))
                        Spacer()
                        if !hasLoaded { ProgressView() }
                    }
                }
            }
        }
        .cardList()
        .overlay {
            if films.isEmpty, others.isEmpty {
                if hasLoaded {
                    ContentUnavailableView(
                        tr("Şu an film bulunamadı"), systemImage: "film",
                        description: Text(tr("Kanalların yayın akışında film görününce burada çıkar.")))
                } else {
                    ProgressView()
                }
            }
        }
        .task(id: model.isLoading(.live)) {
            allDay = await model.allDayFilmChannels()
            while !Task.isCancelled {
                let found = await model.filmsOnAir { if films.isEmpty || !hasLoaded { films = $0 } }
                if !Task.isCancelled {
                    films = found
                    hasLoaded = true
                }
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
    }

    private var details: [String: String] {
        var details: [String: String] = [:]
        for film in films {
            let end = film.programme.end.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale))
            details[film.channel.id] = tr("\(film.info?.name ?? film.programme.title) · bitiş \(end)")
        }
        return details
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
    fileprivate var facts: String { tr("\(minutes) dk · \(owner)") }
}

struct FreeFilmsView: View {
    let group: FreeFilms.Group

    var body: some View {
        ScrollView {
            FreeMix(title: tr("Göz at"), cards: group.films.map { FreeCard($0) }).padding(.top)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12, alignment: .top)], spacing: 18) {
                ForEach(group.films) { FilmCard(film: $0, list: group.list) }
            }
            .padding()
        }
        .navigationTitle(group.genre)
        .navigationBarTitleDisplayMode(.inline)
    }
}
