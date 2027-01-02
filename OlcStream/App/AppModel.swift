import CryptoKit
import Foundation
import Observation
import StreamCore

enum LoadState {
    case idle
    case loading
    case loaded(Catalog)
    case failed(String)
}

enum PlexError: Error {
    case noServer
}

/// Oynatma ekranında açılacak video. Adresi ancak açılırken belirlenir.
enum Video: Hashable {
    case movie(MediaItem)
    case episode(Episode, series: MediaItem)
    case direct(URL)
}

/// Bütün hesapları ve onların tek düzende birleştirilmiş içeriğini tutar.
@MainActor
@Observable
final class AppModel {
    private struct Part: Hashable {
        let sourceID: UUID
        let kind: MediaKind
    }

    private(set) var sources: [Source]
    private var allFavorites: [MediaItem]
    private var allRecents: [MediaItem]
    @ObservationIgnored private var recentDates: [String: Date]
    /// Başka profil açıkken ilk profilin favorileri ve son izlenenleri.
    @ObservationIgnored private var mainLibrary: SavedLibrary?
    /// Son izlenen kanalların kaç saat sonra silineceği.
    static let recentHoursKey = "sonKanallarSaati"
    static let filmHoursKey = "sonFilmlerSaati"
    static let seriesHoursKey = "sonDizilerSaati"
    private(set) var categoryRules = CategoryRules.saved
    /// Kilitli kategoriler bu açılışta şifreyle açıldı mı.
    private var isUnlocked = false
    private(set) var hasLockCode = false
    /// Çocuk modu açıkken yalnızca seçilen kategoriler görünür. Uygulama kapansa da sürer.
    private(set) var isChildMode = UserDefaults.standard.bool(forKey: AppModel.childModeKey)
    private static let childModeKey = "cocukModuAcik"
    /// Gizlenenler de içinde, bütün kategoriler.
    private var categories: [MediaKind: [MediaCategory]] = [:]
    /// Film ve bölümlerde kalınan yer.
    private(set) var progress: WatchProgress
    private(set) var saveFailed = false
    private(set) var lastRefresh: Date?
    /// İçeriği listelerde gösterilmeyen hesaplar. Favoriler ve son izlenenler etkilenmez.
    private var hidden: Set<UUID>
    /// Kullanıcının tür ve kategorilere verdiği sıra.
    private var orders: [String: [String]]
    private var merged: [MediaKind: Catalog] = [:]
    /// Film ve dizi serileri. Listeler hazır olunca arkada bulunur, sekme açılınca beklenmez.
    private var titleSeries: [MediaKind: [FilmSeries]] = [:]
    /// Yalnızca açık eklentilerin listeleri. Ana sayfada hesapların içeriğinden ayrı durur.
    private var addonMerged: [MediaKind: Catalog] = [:]
    private var loading: Set<Part> = []
    private var failures: [Part: String] = [:]

    /// Bağlantısı kurulmuş Plex sunucuları.
    private var plexClients: [UUID: PlexClient] = [:]

    /// Bulunan tanıtım bilgileri. Karşılığı bulunamayanlar da yeniden aranmasın diye `nil` olarak durur.
    @ObservationIgnored private var infos: [String: TitleInfo?] = [:]

    @ObservationIgnored private var addonClients: [UUID: AddonClient] = [:]
    @ObservationIgnored private var stalkerClients: [UUID: StalkerClient] = [:]

    /// Hesapların ayrı ayrı içeriği. Ekranlar yalnızca `merged` değerini kullanır.
    @ObservationIgnored private var parts: [Part: Catalog] = [:]
    @ObservationIgnored private var merging: [MediaKind: Task<Void, Never>] = [:]
    @ObservationIgnored private var waitingMerges: Set<MediaKind> = []
    @ObservationIgnored private var seriesSearches: [MediaKind: Task<Void, Never>] = [:]
    /// Eldeki serilerin hangi hesap ve kategorilerden çıktığı.
    @ObservationIgnored private var seriesScopes: [MediaKind: SeriesScope] = [:]
    /// Hesaplardaki film ve dizi adları. Film oynatan kanallar bunlarla tanınır.
    @ObservationIgnored private var filmNames: [MediaKind: Set<String>] = [:]
    /// Bir hesabın sunucusuna aynı anda tek liste sorulur.
    @ObservationIgnored private var fetchTurns: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var requested: Set<MediaKind> = []
    @ObservationIgnored private let http: any HTTPFetching
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let store: LibraryStore

    init(http: any HTTPFetching, secrets: any SecretStore, store: LibraryStore) {
        self.http = http
        self.secrets = secrets
        self.store = store
        let saved = store.load()
        if saved == nil, !FileManager.default.fileExists(atPath: store.folder.path) {
            // Keychain uygulama silinse de kalır. Yeni kurulumda eski hesaplar temizlenir.
            secrets.deleteAll()
        }
        sources = saved?.sources ?? []
        let profile = Profiles.shared.activeID
        let own = profile == Profile.mainID ? saved : store.loadProfile(profile)
        if profile != Profile.mainID { mainLibrary = saved ?? SavedLibrary() }
        allFavorites = own?.favorites ?? []
        allRecents = own?.recents ?? []
        recentDates = own?.recentDates ?? [:]
        progress = store.loadProgress(of: profile) ?? WatchProgress()
        hidden = Self.savedHidden
        hasLockCode = (try? DeviceSecretStore(files: .live).text(for: Self.lockCodeID)) != nil
        orders = UserDefaults.standard.dictionary(forKey: Self.ordersKey) as? [String: [String]] ?? [:]
    }

    private static var savedHidden: Set<UUID> {
        Set((UserDefaults.standard.stringArray(forKey: hiddenKey) ?? []).compactMap(UUID.init))
    }

    static func live() -> AppModel {
        AppModel(http: URLSessionFetcher(), secrets: DeviceSecretStore(files: .live), store: .live)
    }

    // MARK: - Hesaplar

    /// Hesabı sunucuda doğrular, sonra kaydeder.
    func addAccount(_ account: XtreamAccount, name: String) async throws {
        _ = try await XtreamClient(account: account, http: http).authenticate()
        let source = Source(name: name.isEmpty ? defaultName : name, kind: .xtream)
        try secrets.save(.xtream(account), for: source.id)
        add(source)
    }

    func addPlaylist(at url: URL, name: String) async throws {
        if let account = XtreamAccount(playlistURL: url) {
            return try await addAccount(account, name: name)
        }
        let source = Source(name: name.isEmpty ? defaultName : name, kind: .playlistURL)
        _ = try await Self.fetchPlaylist(url, http: http, store: store, id: source.id)
        try secrets.save(.playlist(url), for: source.id)
        add(source)
    }

    func addPlaylistFile(_ data: Data, name: String) async throws {
        _ = try await Self.parsePlaylist(data)
        let source = Source(name: name.isEmpty ? defaultName : name, kind: .playlistFile)
        try store.savePlaylist(data, for: source.id)
        add(source)
    }

    /// Tarayıcıda onaylanan Plex girişini tamamlar ve erişilebilen her sunucuyu ekler.
    func addPlex(userToken: String, signIn: PlexSignIn, name: String) async throws {
        let servers = try await signIn.servers(userToken: userToken)
        guard !servers.isEmpty else { throw PlexError.noServer }
        let baseName = name.isEmpty ? "Plex" : name
        for server in servers {
            let source = Source(name: servers.count == 1 ? baseName : "\(baseName) · \(server.name)", kind: .plex)
            let access = PlexAccess(device: signIn.device, userToken: userToken, serverID: server.id)
            try secrets.save(.plex(access), for: source.id)
            add(source)
        }
    }

    func addAddon(at url: URL, name: String) async throws {
        let client = try await AddonClient.connect(url, http: http)
        let source = Source(name: name.isEmpty ? client.name : name, kind: .addon)
        try secrets.save(.addon(url), for: source.id)
        addonClients[source.id] = client
        add(source)
    }

    /// Film/dizi sitesi ekler. Girilen adresin ana sayfası ve kategorileri okunur.
    func addSite(at url: URL, name: String) async throws {
        let client = ScraperSiteClient(url: url, http: http, challenge: SiteChallenge.shared)
        _ = try await client.catalog(for: .movie)
        let source = Source(name: name.isEmpty ? client.name : name, kind: .site)
        try secrets.save(.site(url), for: source.id)
        add(source)
    }

    func siteURL(of source: Source) -> URL? {
        guard case .site(let url)? = try? secrets.secret(for: source.id) else { return nil }
        return url
    }

    func addonDetails(of source: Source, renewing: Bool) async throws -> AddonDetails {
        if renewing { addonClients[source.id] = nil }
        return try await addonClient(for: source.id).details
    }

    /// Parola yalnızca giriş için gönderilir, sunucunun verdiği izin saklanır.
    func addMediaServer(at server: URL, username: String, password: String, name: String) async throws {
        let access = try await MediaServerClient.signIn(server: server, username: username, password: password, http: http)
        let source = Source(name: name.isEmpty ? "Jellyfin" : name, kind: .mediaServer)
        try secrets.save(.mediaServer(access), for: source.id)
        add(source)
    }

    /// Hesaplar sayfasındaki sıra. Eklentiler ve siteler yerlerinde kalır.
    func moveAccounts(from offsets: IndexSet, to place: Int) {
        let slots = sources.indices.filter { sources[$0].kind != .addon && sources[$0].kind != .site }
        var accounts = slots.map { sources[$0] }
        let moved = offsets.filter(accounts.indices.contains).map { accounts[$0] }
        let target = place - offsets.count { $0 < place }
        for index in offsets.sorted(by: >) where accounts.indices.contains(index) { accounts.remove(at: index) }
        accounts.insert(contentsOf: moved, at: min(max(target, 0), accounts.count))
        for (slot, account) in zip(slots, accounts) { sources[slot] = account }
        save()
        Task { for kind in MediaKind.allCases { await merge(kind) } }
    }

    /// Eklentiyi bir önceki veya sonraki eklentiyle yer değiştirir. Listelerin birleşme sırası da değişir.
    func moveAddon(_ source: Source, up: Bool) {
        let addons = sources.indices.filter { sources[$0].kind == .addon }
        guard let place = addons.firstIndex(where: { sources[$0].id == source.id }),
            addons.indices.contains(place + (up ? -1 : 1))
        else { return }
        sources.swapAt(addons[place], addons[place + (up ? -1 : 1)])
        save()
        Task { for kind in MediaKind.allCases { await merge(kind) } }
    }

    /// MAC adresini portalda doğrular, sonra kaydeder.
    func addStalker(_ account: StalkerAccount, name: String) async throws {
        let client = StalkerClient(account: account, http: http)
        try await client.authenticate()
        let source = Source(name: name.isEmpty ? defaultName : name, kind: .stalker)
        try secrets.save(.stalker(account), for: source.id)
        stalkerClients[source.id] = client
        add(source)
    }

    func plexSignIn() -> PlexSignIn {
        let key = "plexKimligi"
        let clientID = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
        UserDefaults.standard.set(clientID, forKey: key)
        return PlexSignIn(device: PlexDevice(clientID: clientID), http: http)
    }

    func remove(_ source: Source) {
        plexClients[source.id] = nil
        addonClients[source.id] = nil
        stalkerClients[source.id] = nil
        secrets.delete(id: source.id)
        store.deleteFiles(for: source.id)
        sources.removeAll { $0.id == source.id }
        setHidden(hidden.subtracting([source.id]))
        allFavorites.removeAll { $0.sourceID == source.id }
        allRecents.removeAll { $0.sourceID == source.id }
        updateProgress { $0.removeAll(from: source.id) }
        parts = parts.filter { $0.key.sourceID != source.id }
        failures = failures.filter { $0.key.sourceID != source.id }
        save()
        Task { for kind in MediaKind.allCases { await merge(kind) } }
    }

    // MARK: - Gösterilen hesaplar

    static let hiddenKey = "gizliHesaplar"

    /// Bütün hesaplar gizlenirse, örneğin görünen son hesap silinirse, hepsi gösterilir.
    private var shownSources: [Source] {
        let shown = sources.filter { !hidden.contains($0.id) }
        return shown.isEmpty ? sources : shown
    }

    /// Kurulu ve açık eklentiler. Listeleri ana sayfada ayrı durur; site kategorileri eklentiler gibi
    /// sitedeki adlarıyla ayrı bölümler olur (bkz. addonLists).
    var shownAddons: Set<UUID> {
        Set(shownSources.filter { $0.kind == .addon || $0.kind == .site }.map(\.id))
    }

    func isShown(_ source: Source) -> Bool {
        shownSources.contains { $0.id == source.id }
    }

    /// Son görünen hesap gizlenemez.
    var canHideMore: Bool {
        shownSources.count > 1
    }

    func setShown(_ isShown: Bool, _ source: Source) {
        guard isShown || canHideMore else { return }
        setHidden(isShown ? hidden.subtracting([source.id]) : hidden.union([source.id]))
        Task {
            for kind in MediaKind.allCases { await merge(kind) }
            guard isShown else { return }
            // Gizliyken yüklenmemiş olabilir.
            for kind in requested.intersection(source.mediaKinds)
            where parts[Part(sourceID: source.id, kind: kind)] == nil {
                await load(kind, from: source)
            }
        }
    }

    private func setHidden(_ ids: Set<UUID>) {
        hidden = ids
        UserDefaults.standard.set(ids.map(\.uuidString), forKey: Self.hiddenKey)
    }

    struct AccountReport {
        let status: AccountStatus
        /// Sunucunun yanıt süresi, milisaniye.
        let delay: Int
    }

    func accountReport(of source: Source) async throws -> AccountReport {
        let client = try client(for: source.id)
        let start = ContinuousClock.now
        let status = try await client.authenticate()
        return AccountReport(status: status, delay: Int(start.duration(to: .now) / .milliseconds(1)))
    }

    /// Yalnızca sunucu adresi ve kullanıcı adı ekranda gösterilir, parola gösterilmez.
    func account(of source: Source) -> XtreamAccount? {
        try? client(for: source.id).account
    }

    func rename(_ source: Source, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = sources.firstIndex(where: { $0.id == source.id }) else { return }
        sources[index].name = name
        save()
    }

    /// Yeni bilgiyi sunucuda doğrular, sonra eskisinin yerine kaydeder.
    func update(_ source: Source, account: XtreamAccount) async throws {
        _ = try await XtreamClient(account: account, http: http).authenticate()
        try secrets.save(.xtream(account), for: source.id)
        Task { await refresh(source) }
    }

    func refresh(_ source: Source) async {
        for kind in source.mediaKinds where kind == .live || requested.contains(kind) {
            await load(kind, from: source)
        }
    }

    /// Öğenin hangi hesaptan geldiği. Tek hesap varken gereksiz olduğu için boştur.
    func sourceName(of item: MediaItem) -> String? {
        sources.count > 1 ? sources.first { $0.id == item.sourceID }?.name : nil
    }

    /// İçeriğin bulunduğu bütün hesapların adları. Tek hesap varken boştur.
    func sourceNames(of item: MediaItem) -> [String] {
        guard sources.count > 1 else { return [] }
        let ids = Set(variants(of: item).map(\.sourceID))
        return sources.filter { ids.contains($0.id) }.map(\.name)
    }

    func variants(of item: MediaItem) -> [MediaItem] {
        catalog(of: item.kind)?.variants(of: item) ?? [item]
    }

    /// Film veya dizinin açılacak karşılığı: en son izlenen, hiç izlenmediyse listede görünen.
    func preferredVariant(of item: MediaItem) -> MediaItem {
        variants(of: item).compactMap { progress.latest(of: $0) }.max { $0.date < $1.date }?.item ?? item
    }

    /// Hangi yayının sorunsuz oynadığı. Yalnızca telefonda durur.
    @ObservationIgnored private(set) lazy var streamHistory: StreamHistory = UserDefaults.standard
        .data(forKey: Self.historyKey)
        .flatMap { try? JSONDecoder().decode(StreamHistory.self, from: $0) } ?? StreamHistory()
    private static let historyKey = "yayinGecmisi"

    func updateStreamHistory(_ change: (inout StreamHistory) -> Void) {
        change(&streamHistory)
        UserDefaults.standard.set(try? JSONEncoder().encode(streamHistory), forKey: Self.historyKey)
    }

    /// Canlı kanalı olabilen hesaplar.
    var liveAccounts: [Source] { sources.filter { $0.kind != .addon && $0.mediaKinds.contains(.live) } }

    // MARK: - İzleme geçmişi ve tanıtım bilgisi

    static let tmdbKey = "tmdbAnahtari"

    @ObservationIgnored private var onAir: (checked: Date, films: [FilmOnAir])?

    var titles: TitleCatalog {
        TitleCatalog(http: http, tmdbKey: UserDefaults.standard.string(forKey: Self.tmdbKey) ?? "")
    }

    /// Favori ve izlenen diziler.
    var followedSeries: [MediaItem] {
        var seen = Set<String>()
        return (allFavorites + progress.continueWatching.map(\.item) + progress.watched)
            .filter { $0.kind == .series && seen.insert($0.id).inserted }
    }

    func updateProgress(_ change: (inout WatchProgress) -> Void) {
        change(&progress)
        try? store.saveProgress(progress, of: Profiles.shared.activeID)
    }

    /// Trakt'ta izlenmiş film burada da izlendi olur.
    func markWatchedOnTrakt(_ film: MediaItem, _ info: TitleInfo?) async {
        guard let info, !progress.isWatched(film), let date = await TraktAccount.shared.lastWatch(ofMovie: info.id) else { return }
        guard !progress.isWatched(film) else { return }
        updateProgress { $0.setWatched(true, film, at: date) }
    }

    /// Trakt'ta izlenmiş bölümler burada da izlendi olur. İzlenme zamanları korunur, sıradaki bölüm değişmez.
    func markWatchedOnTrakt(_ series: MediaItem, _ info: TitleInfo?, _ details: SeriesDetails) async {
        guard let info else { return }
        let watched = await TraktAccount.shared.watchedEpisodes(of: info.id)
        let episodes = details.seasons.flatMap(\.episodes)
        let new = episodes.enumerated().filter { watched[$0.element.mark] != nil && !progress.isWatched(series, episode: $0.element.mark) }
        guard !new.isEmpty else { return }
        updateProgress { progress in
            for (index, episode) in new {
                let next = episodes.indices.contains(index + 1) ? episodes[index + 1].mark : nil
                progress.setWatched(true, series, episode: episode.mark, next: next, at: watched[episode.mark] ?? .distantPast)
            }
        }
    }

    /// Son izlenen kanallar, kalınan yerler ve izlendi işaretleri. Hesaplar ve favoriler kalır.
    func clearHistory() {
        updateProgress { $0 = WatchProgress() }
        allRecents = []
        save()
    }

    /// Yalnızca ayarları ilk haline döndürür, hesaplar ve kullanıcının ekledikleri kalır.
    func resetSettings() {
        BackupSettings.reset()
        Names.shared.reload()
        SecureDNS.apply()
        remergeAll()
        Task {
            await AppColor.applyIcon()
            for kind in requested.union([.live]) { await load(kind) }
        }
    }

    /// Hesapları, listeleri ve ayarları siler, uygulamayı kapatır. Sonraki açılış ilk kurulum gibidir.
    func resetEverything() {
        secrets.deleteAll()
        try? FileManager.default.removeItem(at: store.folder)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        let cached = caches.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        for file in cached { try? FileManager.default.removeItem(at: file) }
        if let name = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: name) }
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        // Bellekteki eski ayarlar yeniden yazılmasın.
        exit(0)
    }

    /// IMDb puanı ve görseller. Aynı yapım olduğundan emin olunamazsa `nil` döner.
    func info(for item: MediaItem, originalName: String? = nil, tmdbID: Int? = nil) async -> TitleInfo? {
        if let known = infos[item.id] { return known }
        let guide = titles.guide
        do {
            var info: TitleInfo?
            if let chosen = Names.shared.match(of: item) {
                info = try await guide.info(chosen.id, kind: item.kind)
            } else if let id = item.addonID, id.hasPrefix("tt") {
                info = try await guide.info(id, kind: item.kind)
            } else {
                let shown = item.shownName
                let names = [item.name, shown == item.name ? nil : shown, originalName].compactMap { $0 }
                let hint = TitleHint(names: names, tmdbID: tmdbID)
                info = try await guide.find(hint, kind: item.kind)
            }
            if let found = info { info = await titles.inTurkish(found) }
            infos[item.id] = .some(info)
            return info
        } catch {
            return nil
        }
    }

    /// Kullanıcının seçtiği yapım, aynı filmin öteki hesaplardaki kopyalarında da geçerlidir.
    func setMatch(_ title: TitleInfo?, for item: MediaItem) {
        let copies = [item] + variants(of: item)
        Names.shared.setMatch(title, for: copies)
        for copy in copies { infos[copy.id] = nil }
    }

    /// Türkçe konu: önce TMDB, anahtar yoksa hesabın kendi açıklaması.
    func plot(for item: MediaItem, _ info: TitleInfo?) async -> String? {
        if let info, let plot = await titles.turkishPlot(of: info) { return plot }
        let own: String?
        if item.kind == .series {
            own = try? await seriesDetails(item).plot
        } else {
            own = try? await movieDetails(item).plot
        }
        return own.flatMap { $0.isEmpty ? nil : $0 } ?? info?.plot
    }

    var defaultName: String { "IPTV \(sources.count + 1)" }

    private func add(_ source: Source) {
        sources.append(source)
        save()
        Task {
            for kind in source.mediaKinds where kind == .live || requested.contains(kind) {
                await load(kind, from: source)
            }
        }
    }

    // MARK: - Sıra

    private static let ordersKey = "listeSirasi"

    private static func orderKey(_ level: ListLevel, _ kind: MediaKind) -> String {
        "\(kind.rawValue).\(level.rawValue)"
    }

    func order(of level: ListLevel, in kind: MediaKind) -> [String] {
        orders[Self.orderKey(level, kind)] ?? []
    }

    func setOrder(_ order: [String], of level: ListLevel, in kind: MediaKind) {
        orders[Self.orderKey(level, kind)] = order
        UserDefaults.standard.set(orders, forKey: Self.ordersKey)
    }

    // MARK: - Yedek

    func makeBackup() throws -> Backup {
        Backup(
            entries: try sources.map { source in
                Backup.Entry(
                    source: source,
                    secret: try secrets.secret(for: source.id),
                    playlist: source.kind == .playlistFile ? try store.playlist(for: source.id) : nil)
            },
            favorites: mainLibrary?.favorites ?? allFavorites,
            recents: mainLibrary?.recents ?? allRecents,
            recentDates: mainLibrary.map { $0.recentDates ?? [:] } ?? recentDates,
            orders: orders,
            progress: mainLibrary == nil ? progress : store.loadProgress(),
            settings: try BackupSettings.read(),
            profiles: Profiles.shared.all.filter { $0.id != Profile.mainID }.map { profile in
                let isOpen = profile.id == Profiles.shared.activeID
                return ProfileBackup(
                    profile: profile, library: isOpen ? ownLibrary : store.loadProfile(profile.id) ?? SavedLibrary(),
                    progress: isOpen ? progress : store.loadProgress(of: profile.id))
            })
    }

    // MARK: - Profiller

    private var ownLibrary: SavedLibrary {
        SavedLibrary(favorites: allFavorites, recents: allRecents, recentDates: recentDates)
    }

    /// Favorileri ve izlenenleri seçilen kişininkilerle değiştirir.
    func openProfile(_ id: UUID) {
        let old = Profiles.shared.activeID
        guard id != old else { return }
        save()
        let isMain = id == Profile.mainID
        let own = isMain ? mainLibrary : store.loadProfile(id)
        mainLibrary = isMain ? nil : mainLibrary ?? ownLibrary
        Profiles.shared.open(id)
        // Bu arada kaldırılan hesapların kayıtları açılmaz.
        let known = Set(sources.map(\.id))
        let isKept: (MediaItem) -> Bool = { $0.sourceID.map(known.contains) ?? true }
        allFavorites = (own?.favorites ?? []).filter(isKept)
        allRecents = (own?.recents ?? []).filter(isKept)
        recentDates = own?.recentDates ?? [:]
        progress = store.loadProgress(of: id) ?? WatchProgress()
        dropOldRecents()
        save()
    }

    func deleteProfile(_ id: UUID) {
        guard id != Profile.mainID else { return }
        if id == Profiles.shared.activeID { openProfile(Profile.mainID) }
        Profiles.shared.remove(id)
        store.deleteProfile(id)
    }

    /// Yedekteki profillerden telefonda olmayanları ekler.
    private func restoreProfiles(_ saved: [ProfileBackup]) throws {
        let known = Set(Profiles.shared.all.map(\.id))
        for entry in saved where !known.contains(entry.profile.id) {
            try store.saveProfile(entry.library, for: entry.profile.id)
            if let progress = entry.progress { try store.saveProgress(progress, of: entry.profile.id) }
            Profiles.shared.save(entry.profile)
        }
    }

    /// Yedektekileri var olanlara ekler, telefondaki hesap ve favorileri silmez. Ayarlar yedekteki gibi olur.
    func restore(_ backup: Backup) throws {
        // Yedeğin asıl kayıtları ilk profilindir.
        let opened = Profiles.shared.activeID
        openProfile(Profile.mainID)
        defer { openProfile(opened) }
        try restoreProfiles(backup.profiles ?? [])
        for entry in backup.entries where !sources.contains(where: { $0.id == entry.source.id }) {
            if let secret = entry.secret { try secrets.save(secret, for: entry.source.id) }
            if let playlist = entry.playlist { try store.savePlaylist(playlist, for: entry.source.id) }
            sources.append(entry.source)
        }
        allFavorites += backup.favorites.filter { !isFavorite($0) }
        let known = Set(allRecents.map(\.id))
        allRecents = Array((allRecents + backup.recents.filter { !known.contains($0.id) }).prefix(30))
        recentDates.merge(backup.recentDates ?? [:]) { max($0, $1) }
        orders.merge(backup.orders ?? [:]) { current, saved in current.isEmpty ? saved : current }
        UserDefaults.standard.set(orders, forKey: Self.ordersKey)
        if let saved = backup.progress { updateProgress { $0.merge(saved) } }
        if let settings = backup.settings {
            BackupSettings.apply(settings)
            Names.shared.reload()
            SecureDNS.apply()
            hidden = Self.savedHidden
            categoryRules = .saved
            remergeAll()
        }
        dropOldRecents()
        save()
        Task { for kind in requested.union([.live]) { await load(kind) } }
    }

    /// Üyelik hesabındaki içeriği bu telefondakiyle birleştirir. `base`, iki tarafın en son aynı olduğu hâldir:
    /// yalnızca ona bakılarak "burada silindi" ile "orada eklendi" ayırt edilebilir.
    func merge(_ remote: Backup, base: SyncBase?, key: SymmetricKey) throws {
        let opened = Profiles.shared.activeID
        openProfile(Profile.mainID)
        defer { openProfile(opened) }
        let here = try SyncBase(makeBackup(), key: key)
        let there = try SyncBase(remote, key: key)
        let accounts = SyncChanges(local: here.accounts, remote: there.accounts, base: base?.accounts)
        let favorites = SyncChanges(local: here.favorites, remote: there.favorites, base: base?.favorites)
        let recents = SyncChanges(local: here.recents, remote: there.recents, base: base?.recents)
        for source in sources where accounts.removed.contains(source.id.uuidString) { remove(source) }
        for entry in remote.entries where accounts.updated.contains(entry.source.id.uuidString) {
            guard let index = sources.firstIndex(where: { $0.id == entry.source.id }) else { continue }
            if let secret = entry.secret { try secrets.save(secret, for: entry.source.id) }
            if let playlist = entry.playlist { try store.savePlaylist(playlist, for: entry.source.id) }
            plexClients[entry.source.id] = nil
            addonClients[entry.source.id] = nil
            stalkerClients[entry.source.id] = nil
            sources[index] = entry.source
        }
        allFavorites.removeAll { favorites.removed.contains($0.id) }
        allRecents.removeAll { recents.removed.contains($0.id) }
        // Ayar burada değiştirildiyse buradaki kalır.
        let keepsSettings = base.map { $0.settings != here.settings } ?? false
        try restore(Backup(
            entries: remote.entries.filter { accounts.added.contains($0.source.id.uuidString) },
            favorites: remote.favorites.filter { favorites.added.contains($0.id) },
            recents: remote.recents.filter { recents.added.contains($0.id) },
            recentDates: remote.recentDates,
            orders: remote.orders, progress: remote.progress, settings: keepsSettings ? nil : remote.settings,
            profiles: remote.profiles))
    }

    // MARK: - İçerik

    func state(of kind: MediaKind) -> LoadState {
        if let catalog = merged[kind] { return .loaded(catalog) }
        if loading.contains(where: { $0.kind == kind }) { return .loading }
        let messages = failureMessages(of: kind)
        return messages.isEmpty ? .idle : .failed(messages.joined(separator: "\n"))
    }

    func catalog(of kind: MediaKind) -> Catalog? {
        merged[kind]
    }

    func series(of kind: MediaKind) -> [FilmSeries] { titleSeries[kind] ?? [] }

    func addonLists(of kind: MediaKind) -> [Catalog.Section] {
        addonMerged[kind]?.sections ?? []
    }

    /// Yanıt vermeyen hesaplar, "Ad: sorun" biçiminde. Diğer hesaplar çalışmayı sürdürür.
    func failureMessages(of kind: MediaKind) -> [String] {
        shownSources.compactMap { source in
            failures[Part(sourceID: source.id, kind: kind)].map { message in
                sources.count > 1 ? "\(source.name): \(message)" : message
            }
        }
    }

    /// Listesi hâlâ gelen hesap var mı.
    func isLoading(_ kind: MediaKind) -> Bool {
        loading.contains { $0.kind == kind }
    }

    func supports(_ kind: MediaKind) -> Bool {
        shownSources.contains { $0.mediaKinds.contains(kind) }
    }

    func loadIfNeeded(_ kind: MediaKind) async {
        if requested.insert(kind).inserted { await load(kind, refreshesAll: false) }
    }

    /// Açılışta bütün bölümler birlikte hazırlanır, film ve dizi kanalların inmesini beklemez.
    func loadAllIfNeeded() async {
        let tasks = MediaKind.allCases.map { kind in Task { await loadIfNeeded(kind) } }
        for task in tasks { await task.value }
    }

    /// Telefondaki listeleri gösterir, sonra sunuculardan yeniler. `refreshesAll` kapalıyken yalnızca eskiyenler sorulur.
    func load(_ kind: MediaKind, refreshesAll: Bool = true) async {
        requested.insert(kind)
        if kind == .series { Task { await loadSeriesGenres() } }
        // Ekran kapansa da yükleme sürsün diye ayrı görevde çalışır.
        await Task { await loadSources(kind, refreshesAll: refreshesAll) }.value
    }

    private func loadSources(_ kind: MediaKind, refreshesAll: Bool) async {
        let sources = shownSources.filter {
            $0.mediaKinds.contains(kind) && loading.insert(Part(sourceID: $0.id, kind: kind)).inserted
        }
        let limit = -Self.refreshInterval
        let dates = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, store.savedDate(kind, of: $0)) })
        func isFresh(_ source: Source) -> Bool {
            guard !refreshesAll, parts[Part(sourceID: source.id, kind: kind)] != nil else { return false }
            return source.kind == .playlistFile || (dates[source.id] ?? nil).map { $0.timeIntervalSinceNow > limit } ?? false
        }
        await showPreview(kind)

        // Kayıtlı listelerin hepsi okunduktan sonra bir kez birleştirilir.
        let reads = sources.filter { parts[Part(sourceID: $0.id, kind: kind)] == nil }.map { source in
            (source, Task { try? await Self.readSaved(kind, source: source, store: store) })
        }
        for (source, read) in reads {
            if let saved = await read.value, self.sources.contains(where: { $0.id == source.id }) {
                parts[Part(sourceID: source.id, kind: kind)] = saved
            }
        }
        if !reads.isEmpty { await merge(kind) }

        let fresh = sources.filter(isFresh)
        for source in fresh { loading.remove(Part(sourceID: source.id, kind: kind)) }
        // "Son güncelleme", telefondaki en eski listenin alındığı andır.
        let oldest = fresh.compactMap { dates[$0.id] ?? nil }.min()
        lastRefresh = refreshesAll ? .now : min(lastRefresh ?? .now, oldest ?? .now)

        let freshIDs = Set(fresh.map(\.id))
        let fetches = sources.filter { !freshIDs.contains($0.id) }.map { source in
            Task { await fetch(kind, from: source) }
        }
        for task in fetches { await task.value }
        // Hiçbir hesaptan liste gelmediyse kısa liste de kalkar, sorun ekranda görünür.
        if merged[kind] != nil, !parts.keys.contains(where: { $0.kind == kind }) { await merge(kind) }
        await savePreview(kind)
    }

    /// Asıl listeler okunup birleştirilene kadar geçen açılıştan kalan kısa liste görünür.
    private func showPreview(_ kind: MediaKind) async {
        guard merged[kind] == nil, !isChildMode else { return }
        let hiding = hiddenIDs(in: kind)
        let shown = Set(shownSources.map(\.id))
        guard let (preview, series) = await Self.preview(kind, store: store, sources: shown, hiding: hiding), !preview.isEmpty,
            merged[kind] == nil, !isChildMode, hiding == hiddenIDs(in: kind), shown == Set(shownSources.map(\.id))
        else { return }
        titleSeries[kind] = series
        seriesScopes[kind] = SeriesScope(sources: shownSources.map(\.id), hidden: hiding, allowed: nil)
        merged[kind] = preview
    }

    private func savePreview(_ kind: MediaKind) async {
        await seriesSearches[kind]?.value
        guard let catalog = merged[kind], !isChildMode, !isLoading(kind) else { return }
        // M3U adresleri parola içerebildiği için saklanmaz, adresi olmayan kanal da açılamaz.
        let skipped = Set(sources.filter { $0.kind == .playlistURL || $0.kind == .playlistFile }.map(\.id))
        await Self.save(catalog, kind, skipping: skipped, series: series(of: kind), in: store)
    }

    @concurrent
    private nonisolated static func preview(
        _ kind: MediaKind, store: LibraryStore, sources: Set<UUID>, hiding: Set<String>
    ) async -> (Catalog, [FilmSeries])? {
        guard let preview = store.loadPreview(kind) else { return nil }
        let catalog = Catalog(preview.filtered(sources: sources, hiding: hiding))
        return (catalog, kind == .live ? [] : FilmSeries.all(in: catalog))
    }

    @concurrent
    private nonisolated static func save(
        _ catalog: Catalog, _ kind: MediaKind, skipping skipped: Set<UUID>, series: [FilmSeries], in store: LibraryStore
    ) async {
        try? store.savePreview(catalog.preview(skipping: skipped, series: series), kind)
    }

    private struct SeriesScope: Equatable {
        let sources: [UUID]
        let hidden: Set<String>
        let allowed: Set<String>?
    }

    /// Serileri arkada arar. Yenisi gelene kadar eldekiler durur, gizlenen veya kilitlenen içerikten çıkanlar hemen kalkar.
    private func findSeries(_ kind: MediaKind, in catalog: Catalog?, scope: SeriesScope) {
        guard kind != .live else { return }
        seriesSearches[kind]?.cancel()
        if catalog == nil || seriesScopes[kind] != scope { titleSeries[kind] = nil }
        seriesScopes[kind] = scope
        guard let catalog else { return }
        let isFirst = titleSeries[kind] == nil
        seriesSearches[kind] = Task {
            // Hesaplar art arda yenilenirken her biri için baştan aranmaz.
            if !isFirst { guard (try? await Task.sleep(for: .seconds(2))) != nil else { return } }
            let found = await Task.detached(priority: isFirst ? .userInitiated : .utility) { FilmSeries.all(in: catalog) }.value
            if !Task.isCancelled { titleSeries[kind] = found }
        }
    }

    /// Eskimiş listeleri yeniler. `minimum`, "her açılışta" seçiliyken açık duran uygulamanın durmadan yenilemesini önler.
    func refreshIfStale(minimum: TimeInterval = 0) async {
        await refreshGuideIfStale(minimum: minimum)
        guard let lastRefresh, lastRefresh.timeIntervalSinceNow < -max(Self.refreshInterval, minimum) else { return }
        for kind in requested { await load(kind) }
    }

    private static var refreshInterval: TimeInterval {
        let hours = UserDefaults.standard.object(forKey: LiveSettings.refreshHours) as? Int
        // Elle seçiliyse listeler yalnızca kullanıcı yenileyince sorulur.
        if hours == LiveSettings.manualRefresh { return .greatestFiniteMagnitude }
        return Double(hours ?? LiveSettings.defaultRefreshHours) * 60 * 60
    }

    /// Bütün bölümleri hemen yeniler.
    func refreshAll() async {
        for kind in MediaKind.allCases where supports(kind) { await load(kind) }
    }

    var allFailureMessages: [String] {
        Set(MediaKind.allCases.flatMap(failureMessages)).sorted()
    }

    /// Telefonda kayıtlı listeyi hemen gösterir, sonra sunucudan yeniler.
    private func load(_ kind: MediaKind, from source: Source) async {
        let part = Part(sourceID: source.id, kind: kind)
        guard loading.insert(part).inserted else { return }
        defer { loading.remove(part) }

        if parts[part] == nil, let saved = try? await Self.readSaved(kind, source: source, store: store) {
            await show(saved, as: part)
        }
        await fetch(kind, from: source)
    }

    /// Listeyi sunucudan alır. `loading` içindeki kaydı da kaldırır.
    private func fetch(_ kind: MediaKind, from source: Source) async {
        let part = Part(sourceID: source.id, kind: kind)
        defer { loading.remove(part) }
        let previous = fetchTurns[source.id]
        let turn = Task<Catalog, any Error> {
            await previous?.value
            return try await fetchCatalog(kind, from: source)
        }
        fetchTurns[source.id] = Task { _ = try? await turn.value }
        do {
            await show(try await turn.value, as: part)
            failures[part] = nil
        } catch {
            if sources.contains(where: { $0.id == source.id }) { failures[part] = error.userMessage }
        }
    }

    private func show(_ catalog: Catalog, as part: Part) async {
        // Yükleme sürerken hesap silinmiş olabilir.
        guard sources.contains(where: { $0.id == part.sourceID }) else { return }
        // Site bölümleri eklenti gibi menüdeki kategorileri başlık olur.
        parts[part] = catalog
        await merge(part.kind)
    }

    // MARK: - Dizilerin eksik türleri

    @ObservationIgnored private var seriesGenres = SeriesGenres()
    @ObservationIgnored private var isLoadingSeriesGenres = false

    /// Önce saklanan liste kullanılır, bir ayı geçince yenisi indirilir.
    private func loadSeriesGenres() async {
        guard !isLoadingSeriesGenres else { return }
        isLoadingSeriesGenres = true
        defer { isLoadingSeriesGenres = false }
        let file = URL.cachesDirectory.appending(path: "dizi-turleri.json")
        if seriesGenres.isEmpty, let saved = await Self.savedSeriesGenres(in: file) {
            seriesGenres = saved
            await merge(.series)
        }
        let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if !seriesGenres.isEmpty, let date, date.timeIntervalSinceNow > -30 * 24 * 60 * 60 { return }
        guard let fresh = try? await SeriesGenres.load(http: http), !fresh.isEmpty else { return }
        seriesGenres = fresh
        await merge(.series)
        await Self.save(fresh, in: file)
    }

    @concurrent
    private nonisolated static func savedSeriesGenres(in file: URL) async -> SeriesGenres? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(SeriesGenres.self, from: $0) }
    }

    @concurrent
    private nonisolated static func save(_ genres: SeriesGenres, in file: URL) async {
        try? JSONEncoder().encode(genres).write(to: file, options: .atomic)
    }

    /// Aynı anda tek birleştirme yapılır. O sürerken gelen hesaplar bitince birlikte eklenir.
    private func merge(_ kind: MediaKind) async {
        waitingMerges.insert(kind)
        if let running = merging[kind] { return await running.value }
        let task = Task {
            while waitingMerges.remove(kind) != nil { await mergeOnce(kind) }
            merging[kind] = nil
        }
        merging[kind] = task
        await task.value
    }

    private func hiddenIDs(in kind: MediaKind) -> Set<String> {
        categoryRules.hidden(in: kind).union(isLocked ? categoryRules.locked(in: kind) : [])
    }

    private func allowedIDs(in kind: MediaKind) -> Set<String>? {
        isChildMode ? categoryRules.forChildren(in: kind) : nil
    }

    private func mergeOnce(_ kind: MediaKind) async {
        let sourceIDs = shownSources.map(\.id)
        let catalogs = shownSources.compactMap { source in
            parts[Part(sourceID: source.id, kind: kind)].map { (sourceID: source.id, catalog: $0) }
        }
        // Listeler okunurken ekrandaki kısa liste kaldırılmaz.
        if catalogs.isEmpty, isLoading(kind) { return }
        let hiding = hiddenIDs(in: kind)
        let allowed = allowedIDs(in: kind)
        let films = kind == .live ? filmNames.values.reduce(into: Set()) { $0.formUnion($1) } : []
        let series = kind == .live ? (filmNames[.series] ?? []).subtracting(filmNames[.movie] ?? []) : []
        let result = catalogs.isEmpty
            ? nil : await Self.merged(catalogs, hiding: hiding, only: allowed, seriesGenres: seriesGenres, films: films, series: series)
        // Bu sırada bir kategori kilitlendiyse veya hesap kaldırıldıysa eski sonuç gösterilmez, sıradaki birleştirme verir.
        guard hiding == hiddenIDs(in: kind), allowed == allowedIDs(in: kind), sourceIDs == shownSources.map(\.id) else {
            waitingMerges.insert(kind)
            return
        }
        let addons = shownAddons
        let lists = catalogs.filter { addons.contains($0.sourceID) }
        let mergedAddons = lists.isEmpty || isChildMode ? nil : Catalog(merging: lists)
        addonMerged[kind] = mergedAddons
        findSeries(kind, in: result?.catalog, scope: SeriesScope(sources: sourceIDs, hidden: hiding, allowed: allowed))
        merged[kind] = result?.catalog
        categories[kind] = result?.categories ?? []
        // Çocuk modunun kısa listesi kayıtlı radyoların yerine geçmez.
        if kind != .live {
            let names = await Self.filmNames(in: catalogs.map(\.catalog))
            guard names != filmNames[kind] ?? [] else { return }
            filmNames[kind] = names
            if merged[.live] != nil || merging[.live] != nil { Task { await merge(.live) } }
            return
        }
        guard result != nil, !isChildMode else { return }
        let radios = accountRadios
        await Self.save(radios, in: store)
    }

    // MARK: - Gizli ve kilitli kategoriler

    var favorites: [MediaItem] { allFavorites.filter(isAllowed) }
    var recents: [MediaItem] { allRecents.filter(isAllowed) }
    var continueWatching: [WatchProgress.Entry] { progress.continueWatching.filter { isAllowed($0.item) } }
    var watched: [MediaItem] { progress.watched.filter(isAllowed) }
    func recentlyWatched(_ kind: MediaKind) -> [MediaItem] { progress.recent(kind).filter(isAllowed) }

    /// Şifresi olmayan kilit açılamayacağı için uygulanmaz.
    var isLocked: Bool { categoryRules.hasLocks && hasLockCode && !isUnlocked }

    private func isAllowed(_ item: MediaItem) -> Bool {
        if isChildMode, !categoryRules.forChildren(in: item.kind).contains(item.categoryID) { return false }
        return !isLocked || !categoryRules.locked(in: item.kind).contains(item.categoryID)
    }

    func allCategories(of kind: MediaKind) -> [MediaCategory] { categories[kind] ?? [] }

    func setHiddenCategories(_ ids: Set<String>, in kind: MediaKind) {
        changeRules { $0.setHidden(ids, in: kind) }
    }

    func setLocked(_ isLocked: Bool, _ category: MediaCategory, in kind: MediaKind) {
        var ids = categoryRules.locked(in: kind)
        if isLocked { ids.insert(category.id) } else { ids.remove(category.id) }
        // Kilitleyen kişi sayfada kalabilsin diye kilit hemen kapanmaz.
        isUnlocked = true
        changeRules { $0.setLocked(ids, in: kind) }
    }

    func setLockCode(_ code: String) -> Bool {
        do {
            try lockStore.saveText(code, for: Self.lockCodeID)
            hasLockCode = true
        } catch {
            hasLockCode = false
        }
        return hasLockCode
    }

    func unlockCategories(_ code: String) -> Bool {
        guard let saved = try? lockStore.text(for: Self.lockCodeID), saved == code else { return false }
        isUnlocked = true
        remergeAll()
        return true
    }

    func lockCategories() {
        isUnlocked = false
        remergeAll()
    }

    func setChildCategories(_ ids: Set<String>, in kind: MediaKind) {
        categoryRules.setForChildren(ids, in: kind)
        categoryRules.save()
    }

    func startChildMode() {
        isUnlocked = false
        setChildMode(true)
    }

    /// Şifre yanlışsa çocuk modu sürer.
    func endChildMode(_ code: String) -> Bool {
        guard let saved = try? lockStore.text(for: Self.lockCodeID), saved == code else { return false }
        setChildMode(false)
        return true
    }

    /// iPhone'un kendi şifresiyle çıkış.
    func endChildModeAsOwner() { setChildMode(false) }

    private func setChildMode(_ isOn: Bool) {
        isChildMode = isOn
        UserDefaults.standard.set(isOn, forKey: Self.childModeKey)
        // Yeni liste gelene kadar eskisi görünmez.
        merged = [:]
        seriesSearches.values.forEach { $0.cancel() }
        titleSeries = [:]
        addonMerged = [:]
        remergeAll()
    }

    func removeCategoryLocks() {
        lockStore.delete(id: Self.lockCodeID)
        hasLockCode = false
        changeRules { $0.removeLocks() }
    }

    private func changeRules(_ change: (inout CategoryRules) -> Void) {
        change(&categoryRules)
        categoryRules.save()
        remergeAll()
    }

    private func remergeAll() {
        Task { for kind in requested { await merge(kind) } }
    }

    private static let lockCodeID = UUID(uuidString: "6B1F2C54-3E0B-4B7C-9B0E-0C5D0A7E9A11")!
    private var lockStore: DeviceSecretStore { DeviceSecretStore(files: .live) }

    func movieDetails(_ item: MediaItem) async throws -> MovieDetails {
        if isStalker(item) { return try await stalkerClient(for: item.sourceID).movieDetails(item) }
        if let (client, id) = try mediaServer(item) { return try await client.movieDetails(id: id) }
        if let id = item.addonID { return try await addonClient(for: item.sourceID).movieDetails(id: id) }
        guard let id = item.remoteID else { throw SourceError.unexpectedResponse }
        if isPlex(item) { return try await plexClient(for: item.sourceID).movieDetails(id: id) }
        return try await client(for: item.sourceID).movieDetails(id: id)
    }

    func seriesDetails(_ item: MediaItem) async throws -> SeriesDetails {
        if isStalker(item) { return try await stalkerClient(for: item.sourceID).seriesDetails(item) }
        if let (client, id) = try mediaServer(item) { return try await client.seriesDetails(id: id) }
        if let id = item.addonID { return try await addonClient(for: item.sourceID).seriesDetails(id: id) }
        guard let id = item.remoteID else { throw SourceError.unexpectedResponse }
        if isPlex(item) { return try await plexClient(for: item.sourceID).seriesDetails(id: id) }
        return try await client(for: item.sourceID).seriesDetails(id: id)
    }

    /// Hesaplardan alınan yayın akışları. Seçilen süre dolana kadar sunucuya yeniden sorulmaz.
    @ObservationIgnored private var guideCache: [String: (date: Date, programmes: [Programme])] = [:]
    private(set) var lastGuideRefresh: Date?

    /// Saklanan akışları bırakır, kendi XMLTV adresini hemen indirir. Kanalların akışı açılınca yeniden gelir.
    func refreshGuide() async {
        guideCache = [:]
        onAir = nil
        lastGuideRefresh = .now
        await CustomGuide.shared.refresh()
    }

    /// "Her açılışta" seçiliyken uygulama öne gelince, diğerlerinde süre dolunca yeniler.
    private func refreshGuideIfStale(minimum: TimeInterval) async {
        let last = max(lastGuideRefresh ?? .distantPast, CustomGuide.shared.lastUpdate ?? .distantPast)
        guard last.timeIntervalSinceNow < -max(Double(CustomGuide.hours) * 60 * 60, minimum) else { return }
        await refreshGuide()
    }

    /// Yayın akışı isteğe bağlıdır, sunucu vermezse boş döner.
    func programmes(for item: MediaItem) async -> [Programme] {
        let shift = Double(UserDefaults.standard.integer(forKey: LiveSettings.guideShift)) * 60 * 60
        var programmes = await unshiftedProgrammes(for: item)
        if programmes.isEmpty, item.kind == .live { programmes = await CustomGuide.shared.programmes(for: item.name) }
        guard shift != 0 else { return programmes }
        return programmes.map { Programme(title: $0.title, start: $0.start + shift, end: $0.end + shift) }
    }

    private func unshiftedProgrammes(for item: MediaItem) async -> [Programme] {
        guard item.kind == .live, let id = item.remoteID else { return [] }
        // Sunucu yalnızca sıradaki birkaç programı verir. Sonuncusu başlayınca süre dolmasa da yenisi istenir.
        if let known = guideCache[item.id], known.date.timeIntervalSinceNow > -CustomGuide.maximumAge,
            known.programmes.contains(where: { $0.start > .now }) {
            return known.programmes
        }
        let programmes: [Programme]
        if isStalker(item) {
            programmes = (try? await stalkerClient(for: item.sourceID).programmes(channelID: id)) ?? []
        } else {
            guard let client = try? client(for: item.sourceID) else { return [] }
            programmes = (try? await client.programmes(liveID: id)) ?? []
        }
        if !programmes.isEmpty {
            guideCache[item.id] = (.now, programmes)
            if lastGuideRefresh == nil { lastGuideRefresh = .now }
        }
        return programmes
    }

    /// Hesaplardaki sinema kanalları, son izlenenler ve favoriler başta.
    func filmChannels() async -> [MediaItem] {
        guard let catalog = catalog(of: .live) else { return [] }
        let preferred = allRecents + allFavorites.filter { $0.kind == .live }
        return await Task.detached { catalog.filmChannels(preferred: preferred) }.value
    }

    /// Bütün gün film oynatan kanallar. Yayın akışı gerekmez.
    func allDayFilmChannels() async -> [MediaItem] {
        guard let catalog = catalog(of: .live) else { return [] }
        return await Task.detached { catalog.allDayFilmChannels() }.value
    }

    /// Hesapların akış vermediği kanal sayısı. Akış veren hesap eksiye düşer ve sorulmaya devam eder.
    @ObservationIgnored private var guideMisses: [UUID?: Int] = [:]

    /// Kanalda şu an oynayan film. Bir hesap akış vermiyorsa aynı kanalın öteki hesaplarına bakılır.
    private func filmProgramme(on channel: MediaItem) async -> Programme? {
        var accounts = Set<UUID?>()
        let rivals = ([channel] + variants(of: channel)).filter { accounts.insert($0.sourceID).inserted }
        for stream in rivals.prefix(4) {
            // Art arda on iki kanalda akışı çıkmayan hesap boşuna sorulmaz.
            guard guideMisses[stream.sourceID, default: 0] < 12, !Task.isCancelled else { continue }
            let programmes = await programmes(for: stream)
            if programmes.contains(where: { $0.end > .now }) {
                guideMisses[stream.sourceID] = -1000
                return programmes.film(on: stream)
            }
            guideMisses[stream.sourceID, default: 0] += 1
        }
        return nil
    }

    /// Sinema kanallarında şu an oynayan filmler. Sunucuyu yormamak için aynı anda altı kanala sorulur.
    /// `found`, arama sürerken bulunanları verir.
    func filmsOnAir(found: @MainActor ([FilmOnAir]) -> Void = { _ in }) async -> [FilmOnAir] {
        if let known = onAir, known.checked.timeIntervalSinceNow > -10 * 60 {
            return known.films.filter { $0.programme.end > .now }
        }
        // Hesaplar gelirken bulunan sonuç eksiktir, saklanmaz.
        let isComplete = !isLoading(.live)
        let channels = await filmChannels()
        let titles = titles
        guideMisses = [:]
        var waiting = channels.makeIterator()
        var films: [FilmOnAir] = []
        await withTaskGroup(of: FilmOnAir?.self) { group in
            func ask() {
                guard let channel = waiting.next() else { return }
                group.addTask {
                    guard let programme = await self.filmProgramme(on: channel) else { return nil }
                    let info = try? await titles.film(named: programme.title)
                    return FilmOnAir(channel: channel, programme: programme, info: info)
                }
            }
            for _ in 0..<6 { ask() }
            for await film in group {
                if let film {
                    films.append(film)
                    if films.count == 1 || films.count.isMultiple(of: 6) { found(films.ranked) }
                }
                if films.count < 40 { ask() }
            }
        }
        // Boş sonuç saklanmaz, sunucu o an yanıt vermemiş olabilir.
        guard !Task.isCancelled, isComplete, !films.isEmpty else { return films.ranked }
        onAir = (.now, films.ranked)
        return films.ranked
    }

    func liveURL(for channel: MediaItem) -> URL? {
        if let id = channel.remoteID { return try? client(for: channel.sourceID).account.liveURL(id: id) }
        // Favorilerden açılan M3U kanallarında adres saklanmaz, listeden bulunur.
        return channel.directURL ?? catalog(of: channel.kind)?.item(id: channel.id)?.directURL
    }

    /// Hesaplardaki bütün radyolar. Widget uygulamayı arka planda başlattıysa son bilinen radyolar hemen verilir,
    /// yoksa kanal listesi yüklenir. Bütün hesapların yenilenmesi beklenmez: iPhone o kadar süre tanımaz.
    func radioStations() async -> [RadioStation] {
        var known = accountRadios
        if known.isEmpty {
            let saved = stations(from: await Self.savedRadios(in: store))
            if !saved.isEmpty { return saved }
            Task { await loadIfNeeded(.live) }
            for _ in 0..<80 {
                guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return [] }
                known = accountRadios
                if !known.isEmpty || !isLoading(.live) { break }
            }
        }
        return stations(from: known)
    }

    private var accountRadios: [SavedRadio] {
        (catalog(of: .live)?.liveSections.first { $0.group == .radio }?.sections ?? []).flatMap { section in
            section.items.filter { $0.addonID == nil }.map { SavedRadio(item: $0, category: section.category.name) }
        }
    }

    /// Silinen, gizlenen veya kilitlenen kayıtlar alınmaz.
    private func stations(from radios: [SavedRadio]) -> [RadioStation] {
        let shown = Set(shownSources.map(\.id))
        let hidden = categoryRules.hidden(in: .live)
        var seen = Set<String>()
        return radios.compactMap { radio in
            let item = radio.item
            guard item.sourceID.map(shown.contains) ?? true, !hidden.contains(item.categoryID), isAllowed(item),
                seen.insert(item.id).inserted, let url = liveURL(for: item) else { return nil }
            return RadioStation(item, url: url, category: radio.category)
        }
    }

    @concurrent
    private nonisolated static func savedRadios(in store: LibraryStore) async -> [SavedRadio] { store.loadRadios() }

    @concurrent
    private nonisolated static func save(_ radios: [SavedRadio], in store: LibraryStore) async { try? store.saveRadios(radios) }

    /// Xtream kanalının gömülü oynatıcılara verilecek ham hâli.
    func rawLiveURL(for channel: MediaItem) -> URL? {
        guard let id = channel.remoteID else { return nil }
        return try? client(for: channel.sourceID).account.rawLiveURL(id: id)
    }

    /// Kanala basılınca, farklı hesaplardaki yayınlardan ilk yanıt vereni bulur.
    /// Her hesaptan yalnızca biri sorulur, çünkü çoğu hesap aynı anda tek bağlantıya izin verir.
    func fastestStream(among ranked: [MediaItem]) async -> MediaItem? {
        var accounts = Set<UUID?>()
        let rivals = ranked
            .filter { $0.addonID == nil && accounts.insert($0.sourceID).inserted }
            .compactMap { item in liveURL(for: item).map { (item: item, url: $0) } }
        guard rivals.count > 1 else { return nil }
        return await StreamRace.fastest(among: rivals.map(\.url), http: http, limit: .seconds(1)).map { rivals[$0].item }
    }

    /// Eklenti ve Stalker kanallarında yayın adresi ancak kanal açılırken istenir.
    func resolvedLiveURL(for channel: MediaItem) async throws -> URL {
        if isStalker(channel) { return try await stalkerClient(for: channel.sourceID).streamURL(for: channel) }
        guard let id = channel.addonID else { throw SourceError.unexpectedResponse }
        guard let stream = try await addonClient(for: channel.sourceID).streams(kind: .live, id: id).first else {
            throw AddonError.noStream
        }
        return stream.url
    }

    func streams(for video: Video) async throws -> [StreamChoice] {
        switch video {
        case .movie(let item):
            if isStalker(item) {
                return [StreamChoice(name: "", url: try await stalkerClient(for: item.sourceID).streamURL(for: item))]
            }
            if let (client, id) = try mediaServer(item) { return try await client.streams(id: id) }
            if let id = item.addonID {
                return try await addonStreams(of: item, id: id) { [self] copy in
                    try await streams(for: .movie(copy))
                }
            }
            guard let id = item.remoteID else { throw SourceError.unexpectedResponse }
            if isPlex(item) { return [StreamChoice(name: "", url: try await plexClient(for: item.sourceID).playbackURL(id: id))] }
            let account = try client(for: item.sourceID).account
            return [StreamChoice(name: "", url: account.movieURL(id: id, fileExtension: item.fileExtension ?? "mp4"))]
        case .episode(let episode, let series):
            if isStalker(series) {
                return [StreamChoice(name: "", url: try await stalkerClient(for: series.sourceID).streamURL(for: episode))]
            }
            if let (client, _) = try mediaServer(series), let id = episode.addonID { return try await client.streams(id: id) }
            if let id = episode.addonID {
                return try await addonStreams(of: series, id: id) { [self] copy in
                    let episodes = try await seriesDetails(copy).seasons.flatMap(\.episodes)
                    guard let same = episodes.first(where: { $0.mark == episode.mark }) else { return [] }
                    return try await streams(for: .episode(same, series: copy))
                }
            }
            if isPlex(series) { return [StreamChoice(name: "", url: try await plexClient(for: series.sourceID).playbackURL(id: episode.id))] }
            let account = try client(for: series.sourceID).account
            return [StreamChoice(name: "", url: account.episodeURL(id: episode.id, fileExtension: episode.fileExtension))]
        case .direct(let url):
            return [StreamChoice(name: "", url: url)]
        }
    }

    /// Eklentinin yayını. Eklenti yayın vermiyorsa veya veremiyorsa içerik kullanıcının hesaplarında aranır.
    private func addonStreams(
        of item: MediaItem, id: String, open: (MediaItem) async throws -> [StreamChoice]
    ) async throws -> [StreamChoice] {
        let failure: any Error
        do {
            let addon = try await addonClient(for: item.sourceID)
            guard addon.hasStreams else { return try await streamsInAccounts(of: item, open: open) }
            return try await addon.streams(kind: item.kind, id: id)
        } catch AddonError.notInAccounts {
            throw AddonError.notInAccounts
        } catch SourceError.httpStatus(404) {
            // Çoğu eklenti, yayını olmayan içerikte bu yanıtı verir.
            failure = AddonError.noStream
        } catch {
            failure = error
        }
        try Task.checkCancellation()
        // Yayınsız iki eklenti birbirini yeniden sormasın diye burada yalnızca hesaplara bakılır.
        let own = try? await streamsInAccounts(of: item) { [self] copy in
            guard copy.addonID == nil || isStalker(copy) || isMediaServer(copy) else { return [] }
            return try await open(copy)
        }
        guard let own else { throw failure }
        return own
    }

    /// Hesaplar filmi Türkçe veya özgün adıyla yazabilir, ikisi de aranır.
    private func title(ofAddonItem item: MediaItem) async -> TitleInfo? {
        guard let id = item.addonID, let addon = try? await addonClient(for: item.sourceID),
            var title = try? await addon.title(kind: item.kind, id: id)
        else { return await info(for: item) }
        if title.id.hasPrefix("tt"), let known = try? await titles.guide.info(title.id, kind: item.kind) {
            title.originalName = known.name
        }
        return title
    }

    /// Yalnızca liste veren eklentideki bir içeriği kullanıcının kendi hesaplarında bulur.
    private func streamsInAccounts(
        of item: MediaItem, open: (MediaItem) async throws -> [StreamChoice]
    ) async throws -> [StreamChoice] {
        await loadIfNeeded(item.kind)
        guard let title = await title(ofAddonItem: item), let catalog = self.catalog(of: item.kind) else {
            throw AddonError.notInAccounts
        }
        let copies = await Task.detached { catalog.items(matching: title) }.value
        var choices: [StreamChoice] = []
        for copy in copies {
            let isAddon = sources.contains { $0.id == copy.sourceID && $0.kind == .addon }
            if isAddon, (try? await addonClient(for: copy.sourceID).hasStreams) != true { continue }
            // Siteler yayın adresi vermez, yalnızca listede durur.
            if sources.contains(where: { $0.id == copy.sourceID && $0.kind == .site }) { continue }
            // Bir hesabın yanıt vermemesi diğerlerini engellemez.
            guard let found = try? await open(copy) else { continue }
            let source = [sourceName(of: copy), copy.name].compactMap { $0 }.joined(separator: " · ")
            choices += found.map { StreamChoice(name: $0.name.isEmpty ? source : "\(source) · \($0.name)", url: $0.url) }
        }
        guard !choices.isEmpty else { throw AddonError.notInAccounts }
        return choices
    }

    /// Plex afişleri sunucunun anahtarını ister, diğerleri olduğu gibi açılır.
    func artworkURL(of item: MediaItem) -> URL? {
        guard let url = item.artworkURL, let id = item.sourceID, let client = plexClients[id] else {
            return item.artworkURL
        }
        return client.authorized(url)
    }

    private func isPlex(_ item: MediaItem) -> Bool {
        sources.contains { $0.id == item.sourceID && $0.kind == .plex }
    }

    /// Yalnızca kullanıcının kendi Plex, Jellyfin veya Emby sunucusundaki dosyalar indirilir.
    func canDownload(_ item: MediaItem) -> Bool { isPlex(item) || isMediaServer(item) }

    func serverFile(of item: MediaItem, episode: Episode?) async throws -> ServerFile {
        if let (client, itemID) = try mediaServer(item) {
            // Bölümün kimliği yoksa dizinin tamamı istenmez.
            guard let id = episode == nil ? itemID : episode?.addonID else { throw SourceError.unexpectedResponse }
            return try await client.file(id: id)
        }
        guard let id = episode?.id ?? item.remoteID else { throw SourceError.unexpectedResponse }
        return try await plexClient(for: item.sourceID).file(id: id)
    }

    private func isMediaServer(_ item: MediaItem) -> Bool {
        sources.contains { $0.id == item.sourceID && $0.kind == .mediaServer }
    }

    /// İçerik bir Jellyfin veya Emby sunucusundan geliyorsa sunucusu ve oradaki kimliği.
    private func mediaServer(_ item: MediaItem) throws -> (MediaServerClient, String)? {
        guard isMediaServer(item), let sourceID = item.sourceID, let id = item.addonID else { return nil }
        guard case .mediaServer(let access)? = try secrets.secret(for: sourceID) else { throw StorageError() }
        return (MediaServerClient(access: access, http: http), id)
    }

    /// Jenerik ve özetin yeri. Yalnızca Plex ve Jellyfin bildirir.
    func skips(of video: Video) async -> [SkipSpan] {
        switch video {
        case .movie(let item):
            if let (client, id) = try? mediaServer(item) { return await client.skips(id: id) }
            guard isPlex(item), let id = item.remoteID else { return [] }
            return await (try? plexClient(for: item.sourceID))?.skips(id: id) ?? []
        case .episode(let episode, let series):
            if let (client, _) = try? mediaServer(series), let id = episode.addonID { return await client.skips(id: id) }
            guard isPlex(series) else { return [] }
            return await (try? plexClient(for: series.sourceID))?.skips(id: episode.id) ?? []
        case .direct: return []
        }
    }

    private func isStalker(_ item: MediaItem) -> Bool {
        sources.contains { $0.id == item.sourceID && $0.kind == .stalker }
    }

    private func stalkerClient(for sourceID: UUID?) throws -> StalkerClient {
        if let sourceID, let client = stalkerClients[sourceID] { return client }
        guard let sourceID, case .stalker(let account)? = try secrets.secret(for: sourceID) else { throw StorageError() }
        let client = StalkerClient(account: account, http: http)
        stalkerClients[sourceID] = client
        return client
    }

    private func plexClient(for sourceID: UUID?) async throws -> PlexClient {
        if let sourceID, let client = plexClients[sourceID] { return client }
        return try await connectPlex(sourceID)
    }

    /// Ev içi ve dışı adresler değiştiği için her yenilemede bağlantı yeniden seçilir.
    private func connectPlex(_ sourceID: UUID?) async throws -> PlexClient {
        guard let sourceID, case .plex(let access)? = try secrets.secret(for: sourceID) else { throw StorageError() }
        let client = try await PlexClient.connect(access, http: http)
        plexClients[sourceID] = client
        return client
    }

    private func addonClient(for sourceID: UUID?) async throws -> AddonClient {
        if let sourceID, let client = addonClients[sourceID] { return client }
        guard let sourceID, case .addon(let url)? = try secrets.secret(for: sourceID) else { throw StorageError() }
        let client = try await AddonClient.connect(url, http: http)
        addonClients[sourceID] = client
        return client
    }

    private func client(for sourceID: UUID?) throws -> XtreamClient {
        guard let sourceID, case .xtream(let account)? = try secrets.secret(for: sourceID) else {
            throw StorageError()
        }
        return XtreamClient(account: account, http: http)
    }

    private func fetchCatalog(_ kind: MediaKind, from source: Source) async throws -> Catalog {
        switch source.kind {
        case .xtream:
            return try await Self.fetchAccount(kind, client: try client(for: source.id), store: store, id: source.id)
        case .playlistURL:
            guard case .playlist(let url)? = try secrets.secret(for: source.id) else { throw StorageError() }
            return try await Self.fetchPlaylist(url, http: http, store: store, id: source.id)
        case .playlistFile:
            return try await Self.readSaved(kind, source: source, store: store)
        case .plex:
            let client = try await connectPlex(source.id)
            return try await Self.fetchPlex(kind, client: client, store: store, id: source.id)
        case .mediaServer:
            guard case .mediaServer(let access)? = try secrets.secret(for: source.id) else { throw StorageError() }
            return try await Self.fetchMediaServer(
                kind, client: MediaServerClient(access: access, http: http), store: store, id: source.id)
        case .addon:
            let client = try await addonClient(for: source.id)
            return try await Self.fetchAddon(kind, client: client, store: store, id: source.id)
        case .stalker:
            return try await Self.fetchStalker(kind, client: try stalkerClient(for: source.id), store: store, id: source.id)
        case .site:
            guard case .site(let url)? = try secrets.secret(for: source.id) else { throw StorageError() }
            return try await Self.fetchSite(kind, url: url, http: http, challenge: SiteChallenge.shared, store: store, id: source.id)
        }
    }

    @concurrent
    private nonisolated static func merged(
        _ catalogs: [(sourceID: UUID, catalog: Catalog)], hiding hidden: Set<String>, only allowed: Set<String>?,
        seriesGenres: SeriesGenres, films: Set<String>, series: Set<String>
    ) async -> (catalog: Catalog, categories: [MediaCategory]) {
        (Catalog(merging: catalogs, hiding: hidden, only: allowed, seriesGenres: seriesGenres, films: films, series: series), Catalog.categories(merging: catalogs))
    }

    @concurrent
    private nonisolated static func filmNames(in catalogs: [Catalog]) async -> Set<String> { Catalog.filmNames(in: catalogs) }

    // Büyük listeler arayüzü dondurmasın diye ana iş parçacığının dışında okunur ve yazılır.
    // Önbelleğe yazılamaması içeriği göstermeye engel değildir.

    @concurrent
    private nonisolated static func fetchAccount(
        _ kind: MediaKind, client: XtreamClient, store: LibraryStore, id: UUID
    ) async throws -> Catalog {
        let catalog = try await client.catalog(for: kind)
        try? store.cache(catalog, kind, for: id)
        return catalog
    }

    @concurrent
    private nonisolated static func fetchPlex(
        _ kind: MediaKind, client: PlexClient, store: LibraryStore, id: UUID
    ) async throws -> Catalog {
        let catalog = try await client.catalog(for: kind)
        try? store.cache(catalog, kind, for: id)
        return catalog
    }

    @concurrent
    private nonisolated static func fetchMediaServer(
        _ kind: MediaKind, client: MediaServerClient, store: LibraryStore, id: UUID
    ) async throws -> Catalog {
        let catalog = try await client.catalog(for: kind)
        try? store.cache(catalog, kind, for: id)
        return catalog
    }

    @concurrent
    private nonisolated static func fetchAddon(
        _ kind: MediaKind, client: AddonClient, store: LibraryStore, id: UUID
    ) async throws -> Catalog {
        let catalog = try await client.catalog(for: kind)
        try? store.cache(catalog, kind, for: id)
        return catalog
    }

    @concurrent
    private nonisolated static func fetchSite(
        _ kind: MediaKind, url: URL, http: any HTTPFetching, challenge: any SiteChallengeSolving,
        store: LibraryStore, id: UUID
    ) async throws -> Catalog {
        let catalog = try await ScraperSiteClient(url: url, http: http, challenge: challenge).catalog(for: kind)
        try? store.cache(catalog, kind, for: id)
        return catalog
    }

    @concurrent
    private nonisolated static func fetchStalker(
        _ kind: MediaKind, client: StalkerClient, store: LibraryStore, id: UUID
    ) async throws -> Catalog {
        let catalog = try await client.catalog(for: kind)
        try? store.cache(catalog, kind, for: id)
        return catalog
    }

    @concurrent
    private nonisolated static func fetchPlaylist(
        _ url: URL, http: any HTTPFetching, store: LibraryStore, id: UUID
    ) async throws -> Catalog {
        let data = try await http.data(from: url)
        let catalog = try M3UPlaylist.catalog(from: data)
        try? store.cachePlaylist(data, for: id)
        return catalog
    }

    @concurrent
    private nonisolated static func parsePlaylist(_ data: Data) async throws -> Catalog {
        try M3UPlaylist.catalog(from: data)
    }

    @concurrent
    private nonisolated static func readSaved(
        _ kind: MediaKind, source: Source, store: LibraryStore
    ) async throws -> Catalog {
        switch source.kind {
        case .xtream, .plex, .mediaServer, .addon, .stalker, .site: try store.cachedCatalog(kind, for: source.id)
        case .playlistURL, .playlistFile: try M3UPlaylist.catalog(from: store.playlist(for: source.id))
        }
    }

    // MARK: - Favoriler ve son izlenenler

    func isFavorite(_ item: MediaItem) -> Bool {
        let ids = Set(variants(of: item).map(\.id)).union([item.id])
        return allFavorites.contains { ids.contains($0.id) }
    }

    func toggleFavorite(_ item: MediaItem) {
        if isFavorite(item) {
            let ids = Set(variants(of: item).map(\.id)).union([item.id])
            allFavorites.removeAll { ids.contains($0.id) }
        } else {
            allFavorites.append(item)
        }
        save()
    }

    /// Süresi dolan son izlenen kanalları, filmleri ve dizileri siler. Film ve dizide süre seçilmediyse silinmez.
    func dropOldRecents() {
        var left = progress
        left.removeAll(.movie, olderThan: UserDefaults.standard.integer(forKey: Self.filmHoursKey))
        left.removeAll(.series, olderThan: UserDefaults.standard.integer(forKey: Self.seriesHoursKey))
        if left != progress { updateProgress { $0 = left } }
        let hours = UserDefaults.standard.object(forKey: Self.recentHoursKey) as? Int ?? RecentChannels.defaultHours
        let kept = RecentChannels.remaining(allRecents.map(\.id), watchedAt: recentDates, hours: hours)
        guard kept != recentDates else { return }
        recentDates = kept
        if kept.count < allRecents.count { allRecents.removeAll { kept[$0.id] == nil } }
        save()
    }

    /// Görünen favorileri yeni sıraya koyar. Gizli veya kilitli olanlar yerinde kalır.
    func arrangeFavorites(_ items: [MediaItem]) {
        let moved = Set(items.map(\.id))
        var next = items.makeIterator()
        allFavorites = allFavorites.map { moved.contains($0.id) ? next.next() ?? $0 : $0 }
        save()
    }

    func removeRecent(_ channel: MediaItem) {
        allRecents.removeAll { $0.id == channel.id }
        recentDates[channel.id] = nil
        save()
    }

    func markWatched(_ channel: MediaItem) {
        recentDates[channel.id] = .now
        allRecents = Array(([channel] + allRecents.filter { $0.id != channel.id }).prefix(30))
        save()
    }

    private func save() {
        do {
            var main = mainLibrary ?? ownLibrary
            main.sources = sources
            try store.save(main)
            if mainLibrary != nil { try store.saveProfile(ownLibrary, for: Profiles.shared.activeID) }
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}
