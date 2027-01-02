import StreamCore
import SwiftUI
import UIKit
import UserNotifications

/// Bildirimden veya ana ekrandaki simgenin menüsünden açılan içerik.
@MainActor
@Observable
final class AppLinks {
    static let shared = AppLinks()
    private nonisolated static let itemKey = "icerik"

    enum Destination: Identifiable {
        case item(MediaItem)
        case title(TitleInfo)
        case page(HomeScreenAction)
        case film(WatchRequest)

        var id: String {
            switch self {
            case .item(let item): item.id
            case .title(let title): title.id
            case .page(let action): action.rawValue
            case .film(let request): request.video.id
            }
        }
    }

    var destination: Destination?
    /// Geçilmesi istenen sekme.
    var requestedTab: MediaKind?
    /// Ayarlar kapanıp ana sayfanın başı görünsün.
    var requestsHome = false
    var requestsDiscover = false
    var requestsCameras = false
    var requestsWeather = false
    var requestsSports = false
    var requestsRadio = false
    /// Hava sayfası radar açık gelsin.
    var requestsRadar = false

    /// Widget'tan içeriğe giden adres. Yalnızca hesapta zaten bulunan içerik açılır.
    nonisolated static func url(for item: MediaItem) -> URL? {
        var parts = URLComponents()
        parts.scheme = "olcstream"
        parts.host = "icerik"
        parts.queryItems = [URLQueryItem(name: "tur", value: item.kind.rawValue), URLQueryItem(name: "id", value: item.id)]
        return parts.url
    }

    func open(_ url: URL, in model: AppModel) async {
        let values = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let id = values.first(where: { $0.name == "id" })?.value,
            let kind = values.first(where: { $0.name == "tur" })?.value.flatMap(MediaKind.init(rawValue:))
        else { return }
        // Listeler beklenmeden açılır, yayın adresi sayfada hesaptan bulunur.
        if let item = Self.kept[id], item.kind == kind {
            destination = .item(item)
            return
        }
        // Uygulama yeni açıldıysa listeler birkaç saniyede gelir.
        await model.loadIfNeeded(kind)
        for _ in 0..<40 {
            let known = model.continueWatching.map(\.item) + (model.catalog(of: kind)?.newest ?? [])
            if let item = known.first(where: { $0.id == id && $0.kind == kind }) {
                destination = .item(item)
                return
            }
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
        }
    }

    private static var keptFile: URL { URL.applicationSupportDirectory.appending(path: "widget-icerik.json") }

    private static var kept: [String: MediaItem] {
        (try? Data(contentsOf: keptFile)).flatMap { try? JSONDecoder().decode([String: MediaItem].self, from: $0) } ?? [:]
    }

    /// Widget eski listeyi gösteriyor olabilir, bu yüzden önceki içerik de bir süre kalır.
    static func keep(_ items: [MediaItem]) {
        guard !items.isEmpty else { return }
        var all = kept
        if all.count > 400 { all = [:] }
        for item in items { all[item.id] = item }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: keptFile, options: .atomic)
    }

    /// Öğenin yayın adresi saklanmaz, açılırken hesaptan bulunur.
    nonisolated static func info(for item: MediaItem) -> [String: Data] {
        (try? JSONEncoder().encode(item)).map { [itemKey: $0] } ?? [:]
    }

    nonisolated static func item(in info: [AnyHashable: Any]?) -> MediaItem? {
        (info?[itemKey] as? Data).flatMap { try? JSONDecoder().decode(MediaItem.self, from: $0) }
    }

    /// Simge menüsünü ayarda seçilenlerle doldurur. iOS en çok dördünü gösterir, boş yer kalırsa favori kanallar girer.
    static func updateHomeScreenMenu(_ model: AppModel) {
        var entries: [UIApplicationShortcutItem] = HomeScreenAction.chosen.compactMap { action in
            switch action {
            case .favorites: nil
            case .lastChannel: model.recents.first.map { shortcut(to: $0, title: action.name, subtitle: $0.name, symbol: action.symbol) }
            case .continueWatching:
                model.continueWatching.first.map {
                    shortcut(to: $0.item, title: action.name, subtitle: $0.item.name, symbol: action.symbol)
                }
            default:
                UIApplicationShortcutItem(
                    type: action.rawValue, localizedTitle: action.name, localizedSubtitle: nil,
                    icon: UIApplicationShortcutIcon(systemImageName: action.symbol))
            }
        }
        if HomeScreenAction.chosen.contains(.favorites) {
            entries += model.favorites.filter { $0.kind == .live }
                .map { shortcut(to: $0, title: $0.name, subtitle: nil, symbol: "star") }
        }
        UIApplication.shared.shortcutItems = Array(entries.prefix(HomeScreenAction.limit))
    }

    private static func shortcut(
        to item: MediaItem, title: String, subtitle: String?, symbol: String
    ) -> UIApplicationShortcutItem {
        UIApplicationShortcutItem(
            type: "icerik", localizedTitle: title, localizedSubtitle: subtitle,
            icon: UIApplicationShortcutIcon(systemImageName: symbol),
            userInfo: info(for: item).mapValues { $0 as NSData })
    }

    func open(_ shortcut: UIApplicationShortcutItem) {
        if let item = Self.item(in: shortcut.userInfo) {
            destination = .item(item)
        } else if let action = HomeScreenAction(rawValue: shortcut.type) {
            open(action)
        }
    }

    func open(_ action: HomeScreenAction) {
        if let tab = action.tab {
            destination = nil
            requestedTab = tab
        } else if action == .cameras {
            destination = nil
            requestsCameras = true
        } else if action == .weather || action == .radar {
            destination = nil
            requestsRadar = action == .radar
            requestsWeather = true
        } else if action == .sports {
            destination = nil
            requestsSports = true
        } else if action == .radio {
            destination = nil
            requestsRadio = true
        } else {
            destination = .page(action)
        }
    }
}

/// Ana ekranda simgeye basılı tutunca çıkabilen seçenekler.
enum HomeScreenAction: String, CaseIterable, Identifiable {
    case continueWatching = "devamEt"
    case newest = "yeniEklenenler"
    case live = "canli"
    case movies = "filmler"
    case series = "diziler"
    case radio = "radyo"
    case lastChannel = "sonKanal"
    case calendar = "takvim"
    case library = "kitaplik"
    case favorites = "favoriKanallar"
    case cameras = "kameralar"
    case suggestions = "neIzlesem"
    case followed = "takip"
    case weather = "hava"
    case radar = "radar"
    case sports = "spor"

    static let storageKey = "simgeMenusu"
    static let limit = 4

    var id: Self { self }

    var name: String {
        switch self {
        case .lastChannel: tr("Son kanal")
        case .continueWatching: tr("İzlemeye devam et")
        case .newest: tr("Yeni eklenenler")
        case .live: tr("Canlı TV")
        case .movies: tr("Filmler")
        case .series: tr("Diziler")
        case .radio: tr("Radyo")
        case .calendar: tr("Takvim")
        case .library: tr("Kitaplık")
        case .favorites: tr("Favori kanallar")
        case .cameras: tr("Kameralar")
        case .suggestions: tr("Ne izlesem?")
        case .followed: tr("Takip ettiklerim")
        case .weather: tr("Hava durumu")
        case .radar: tr("Hava radarı")
        case .sports: tr("Spor radarı")
        }
    }

    var symbol: String {
        switch self {
        case .lastChannel: "arrow.uturn.backward"
        case .continueWatching: "play.circle"
        case .newest: "sparkles"
        case .live: MediaKind.live.symbol
        case .movies: MediaKind.movie.symbol
        case .series: MediaKind.series.symbol
        case .radio: "radio"
        case .calendar: "calendar"
        case .library: "books.vertical"
        case .favorites: "star"
        case .cameras: "video"
        case .suggestions: "sparkles.tv"
        case .followed: "bell.badge"
        case .weather: "cloud.sun"
        case .radar: "cloud.rain"
        case .sports: "sportscourt"
        }
    }

    /// Bir sekmeyi açıyorsa o sekme.
    var tab: MediaKind? {
        switch self {
        case .live: .live
        case .movies: .movie
        case .series: .series
        default: nil
        }
    }

    /// Kullanıcının sırasıyla. Gösterilecek içeriği olmayanın yerini sıradaki alır.
    static var chosen: [HomeScreenAction] {
        guard let saved = UserDefaults.standard.stringArray(forKey: storageKey) else {
            return [.continueWatching, .newest, .live, .movies, .series, .radio]
        }
        return saved.compactMap(HomeScreenAction.init)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Downloads.shared.start()
        return true
    }

    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        // Uygulama kapalıyken yapılan seçim buradan gelir.
        if let shortcut = options.shortcutItem { AppLinks.shared.open(shortcut) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    /// Uygulama açıkken de bildirim görünür.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let item = AppLinks.item(in: response.notification.request.content.userInfo) else { return }
        await MainActor.run { AppLinks.shared.destination = .item(item) }
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem
    ) async -> Bool {
        AppLinks.shared.open(shortcutItem)
        return true
    }
}

/// Hesaplara en son eklenen filmler.
private struct NewestPage: View {
    @Environment(AppModel.self) private var model
    @State private var hasLoaded = false

    var body: some View {
        Group {
            if let newest = model.catalog(of: .movie)?.newest, !newest.isEmpty {
                CategoryView(title: tr("Yeni eklenenler"), items: newest)
            } else if hasLoaded, !model.isLoading(.movie) {
                ContentUnavailableView(tr("Yeni eklenen film yok"), systemImage: "sparkles")
            } else {
                // İlk gelen hesap tarih vermeyebilir, öbürleri gelene kadar sayfa boş durmasın.
                ProgressView(tr("Yükleniyor"))
            }
        }
        .navigationTitle(tr("Yeni eklenenler"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.loadIfNeeded(.movie)
            hasLoaded = true
        }
    }
}

/// Bağlantıyla açılan içeriği bütün sekmelerin üzerinde gösterir.
struct LinkedContent: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var links = AppLinks.shared

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $links.destination) { destination in
                NavigationStack {
                    Group {
                        switch destination {
                        case .title(let title): TitleView(title: title)
                        case .film(let request): WatchView(request: request)
                        case .page(.radio): RadioView()
                        case .page(.newest): NewestPage()
                        case .page(.calendar): CalendarView()
                        case .page(.suggestions): SuggestionsView()
                        case .page(.followed): FollowedProgrammesView()
                        case .page: CollectionView()
                        case .item(let item):
                            switch item.kind {
                            case .live: LivePlayerView(item: item)
                            case .movie: MovieView(item: item)
                            case .series: SeriesView(item: item)
                            }
                        }
                    }
                    .mediaDestinations()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Kapat"), systemImage: "xmark") { links.destination = nil }
                        }
                    }
                }
                .id(destination.id)
            }
            .onOpenURL { url in
                // Widget düğmeleri: "olcstream://sayfa/radyo".
                if url.scheme == "olcstream", url.host() == "sayfa",
                    let action = HomeScreenAction(rawValue: url.lastPathComponent)
                {
                    switch action {
                    case .lastChannel:
                        if let channel = model.recents.first { links.destination = .item(channel) }
                    case .continueWatching:
                        if let entry = model.continueWatching.first {
                            links.destination = .item(entry.item)
                        } else {
                            links.open(.library)
                        }
                    default: links.open(action)
                    }
                    return
                }
                if url.scheme == "olcstream", url.host() == "icerik" {
                    Task { await links.open(url, in: model) }
                    return
                }
                if let id = FilmFeed.filmID(in: url) {
                    links.destination = .film(NewFilms.shared.request(for: id))
                    return
                }
                guard let link = TitleLink(url: url) else { return }
                Task {
                    if let title = try? await model.titles.guide.info(link.id, kind: link.kind) {
                        links.destination = .title(title)
                    }
                }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                // Menü yalnızca uygulamadan çıkınca görülebilir.
                if phase != .active { AppLinks.updateHomeScreenMenu(model) }
            }
    }
}
