import StreamCore
import SwiftUI

/// Maçlar yalnızca Spor sekmesinde görünür. Takım seçilmişse widget ve bildirim için ana sayfadan da yenilenir,
/// açılışı yavaşlatmasın diye listelerden sonra. Ayrı durur: sekme değişince ana sayfa yeniden kurulmaz.
private struct MatchRefresh: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.isTabVisible) private var isTabVisible
    /// Ana sayfada maç satırı açık.
    let hasMatchRow: Bool

    func body(content: Content) -> some View {
        content.task(id: "\(isTabVisible)-\(hasMatchRow)") {
            guard isTabVisible, hasMatchRow || !SportsModel.shared.teams.isEmpty else { return }
            try? await Task.sleep(for: .seconds(hasMatchRow ? 1 : 4))
            guard !Task.isCancelled else { return }
            await SportsModel.shared.refresh()
            await SportsModel.shared.findChannels(in: model)
            guard hasMatchRow, !Task.isCancelled else { return }
            await SportsModel.shared.followScores()
        }
    }
}

/// Hesaplardaki kanal, film ve diziler. Tanıtım ve eklenti sıraları yalnızca açık bir eklenti varken eklenir.
struct HomeView: View {
    enum Page: Hashable {
        case library
        case calendar
        case suggestions
        case newest(MediaKind)
        case genre(Genre)
        case platform(Platform)
        case addonList(MediaKind, String)
        case category(MediaKind, String)
        case favorites(MediaKind)
        case featured
        case continuing
        case platforms
        case recentChannels
        case nextEpisodes
        case recent(MediaKind)
        case search
        case popular([MediaItem])
        case today(TitleShelf)
    }

    @Environment(AppModel.self) private var model
    @AppStorage(MainTab.storageKey) private var savedTabs = ""
    @AppStorage(HomeRow.storageKey) private var savedRows = ""
    @AppStorage(HomeRow.hiddenKey) private var savedHidden = ""
    @AppStorage(HomeRow.openedKey) private var savedOpened = ""
    @AppStorage(HomeRow.simpleKey) private var isSimple = false
    @AppStorage(HomeRow.simpleFavoritesKey) private var simpleFavorites = true
    @AppStorage(AppModel.tmdbKey) private var tmdbKey = ""
    @AppStorage(HomeDesign.storageKey) private var design = HomeDesign.standard
    @Environment(\.colorScheme) private var scheme
    @State private var rows: [TitleShelf.ID: [TitleInfo]] = [:]
    /// Aşağı çekilince artar ve bütün sıraları yeniden ister.
    @State private var refreshes = 0
    /// Standart dışındaki tasarımlarda Popüler rafı.
    @State private var popular: [MediaItem] = []
    @AppStorage(HomeRow.accountLimitKey) private var accountLimit = 0
    @AppStorage(HomeRow.capsulesKey) private var showsCapsules = false
    @State private var showsSettings = false
    @State private var showsAccounts = false
    @State private var showsAddAccount = false
    @AppStorage(Interface.storageKey) private var interface = Interface.modern
    @State private var path = NavigationPath()
    @State private var refreshNote: String?

    private var showsDiscover: Bool { !MainTab.tabs(from: savedTabs).contains(.discover) }

    @ToolbarContentBuilder
    private var buttons: some ToolbarContent {
        ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
        ToolbarItem(placement: .topBarLeading) {
            NavigationLink(value: Page.suggestions) { Label(tr("Ne izlesem?"), systemImage: "wand.and.stars") }
        }
        // Keşfet sekme çubuğunda değilse buradan açılır.
        if showsDiscover {
            ToolbarItem(placement: .topBarLeading) {
                Button(tr("Keşfet"), systemImage: MainTab.discover.symbol) { AppLinks.shared.requestsDiscover = true }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            NavigationLink(value: Page.calendar) { Label(tr("Takvim"), systemImage: "calendar") }
            NavigationLink(value: Page.library) { Label(tr("Kitaplık"), systemImage: "books.vertical") }
            accountMenu
            Button(tr("Ayarlar"), systemImage: "gearshape") { showsSettings = true }
        }
    }

    /// Klasik'te üstte iki düğme vardır: solda menü, sağda hesaplar.
    @ToolbarContentBuilder
    private var classicButtons: some ToolbarContent {
        ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
        ToolbarItem(placement: .topBarLeading) {
            Menu(tr("Menü"), systemImage: "ellipsis") {
                Button(tr("Ayarlar"), systemImage: "gearshape") { showsSettings = true }
                Button(tr("Yenile"), systemImage: "arrow.clockwise") { refreshLists() }
                Button(tr("Ara"), systemImage: "magnifyingglass") { path.append(Page.search) }
                Divider()
                Button(tr("Ne izlesem?"), systemImage: "wand.and.stars") { path.append(Page.suggestions) }
                Button(tr("Takvim"), systemImage: "calendar") { path.append(Page.calendar) }
                Button(tr("Kitaplık"), systemImage: "books.vertical") { path.append(Page.library) }
                if showsDiscover {
                    Button(tr("Keşfet"), systemImage: MainTab.discover.symbol) { AppLinks.shared.requestsDiscover = true }
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) { accountMenu }
    }

    private var accountMenu: some View {
        AccountMenu(add: { showsAddAccount = true }, manage: { showsAccounts = true })
    }

    private func refreshLists() {
        guard refreshNote == nil else { return }
        refreshNote = tr("Yenileniyor")
        Task {
            await model.refreshAll()
            refreshNote = tr("İçerik yenilendi")
            try? await Task.sleep(for: .seconds(2))
            refreshNote = nil
        }
    }

    @ViewBuilder
    private var refreshLabel: some View {
        if let refreshNote {
            Text(refreshNote)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glass(in: .capsule)
                .transition(.opacity)
        }
    }

    private var shelves: [TitleShelf] {
        TitleShelf.all(hasTMDBKey: model.titles.hasTMDBKey, year: Calendar.current.component(.year, from: .now))
    }

    private var hasAddons: Bool { !model.shownAddons.isEmpty }

    var body: some View {
        NavigationStack(path: $path) {
            page
            .safeAreaInset(edge: .top, spacing: 0) { if showsCapsules { AccountCapsules() } }
            .weatherOnTop()
            .environment(\.colorScheme, designScheme ?? scheme)
            .toolbarColorScheme(designScheme, for: .navigationBar)
            .navigationTitle(tr("Ana sayfa"))
            .navigationBarTitleDisplayMode(.inline)
            // Düğmelerden yer kalmayınca "Ana..." diye kesiliyordu, adı alt çubukta da yazıyor.
            .toolbar { if interface == .classic { classicButtons } else { buttons } }
            .overlay(alignment: .top) { refreshLabel }
            .mediaDestinations()
            .sportsDestinations()
            .navigationDestination(for: TitleShelf.self) { ShelfView(shelf: $0) }
            .navigationDestination(for: SmartList.self) { SmartListPage(id: $0.id) }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .search: SearchEverywhere()
                case .popular(let items): CategoryView(title: tr("Popüler"), items: items)
                case .today(let shelf): ShelfView(shelf: shelf)
                case .library: CollectionView()
                case .favorites(let kind):
                    CategoryView(title: favoritesTitle(kind), items: model.favorites.filter { $0.kind == kind })
                case .featured: CategoryView(title: tr("Ne izlemeli?"), items: suggestions)
                case .continuing: CategoryView(title: tr("İzlemeye devam et"), items: continuingItems)
                case .recentChannels: CategoryView(title: tr("Son izlenen kanallar"), items: recentChannels)
                case .nextEpisodes: CategoryView(title: tr("Sıradaki bölüm"), items: nextEpisodes.map(\.item))
                case .recent(let kind): CategoryView(title: recentTitle(kind), items: model.recentlyWatched(kind))
                case .platforms: PlatformGrid(platforms: shownPlatforms)
                case .calendar: CalendarView()
                case .suggestions: SuggestionsView()
                case .newest(let kind):
                    CategoryView(title: tr("Yeni eklenenler"), items: fromAccounts(model.catalog(of: kind)?.newest ?? []))
                case .genre(let genre):
                    CategoryView(
                        title: genre.shownValue,
                        items: fromAccounts(model.catalog(of: .movie)?.genres.first { $0.genre == genre }?.items ?? []))
                case .platform(let platform):
                    PlatformPage(platform: platform, series: items(of: platform, .series), films: items(of: platform, .movie))
                case .category(let kind, let id):
                    let section = model.catalog(of: kind)?.sections.first { $0.id == id }
                    CategoryView(title: section?.category.name ?? "", items: section?.items ?? [])
                case .addonList(let kind, let id):
                    let list = model.addonLists(of: kind).first { $0.id == id }
                    CategoryView(title: list?.category.name ?? "", items: list?.items ?? [])
                }
            }
        }
        .transformEnvironment(\.isTabVisible) { if showsSettings || showsAccounts || showsAddAccount { $0 = false } }
        .sheet(isPresented: $showsSettings) { AccountsView() }
        .task(id: AppLinks.shared.requestsHome) {
            guard AppLinks.shared.requestsHome else { return }
            // Seçim menüsü kapanmadan pencere kapatılamaz.
            try? await Task.sleep(for: .seconds(0.35))
            path = NavigationPath()
            showsSettings = false
            AppLinks.shared.requestsHome = false
        }
        .sheet(isPresented: $showsAddAccount) { AddSourceView() }
        .sheet(isPresented: $showsAccounts) {
            NavigationStack {
                AccountListView().toolbar { Button(tr("Bitti")) { showsAccounts = false } }
            }
            .modifier(MenuTint())
        }
        // Anahtar eklenince bütün sıralar Türkçe kaynaktan yeniden gelir.
        .onChange(of: tmdbKey) { rows = [:] }
        .task {
            await model.loadAllIfNeeded()
        }
        .modifier(MatchRefresh(hasMatchRow: hasMatchRow))
    }

    private var designScheme: ColorScheme? { isSimple || shownBlocks.isEmpty ? nil : design.scheme }

    /// Hesap yokken veya listeler gelirken Standart görünüm durumu yazar.
    @ViewBuilder
    private var page: some View {
        let blocks: [HomeBlock] = design == .standard || isSimple ? [] : shownBlocks
        if blocks.isEmpty {
            ScrollView {
                ShelfStack {
                    accountState.padding(.bottom, ShelfStack<EmptyView>.gap)
                    if isSimple { HomeShortcuts().padding(.bottom, ShelfStack<EmptyView>.gap) }
                    ForEach(shownRows) { row(for: $0) }
                    if hasAddons, !isSimple { addonRows }
                }
                .padding(.vertical)
            }
            .refreshable { await refresh() }
        } else {
            HomeDesigned(design: design, blocks: blocks, hasExtra: hasAddons || !looseRows.isEmpty, refresh: { await refresh() }) {
                ForEach(shownRows.filter { $0 != .standard(.featured) }) { row(for: $0) }
            } extra: {
                // Kapak'ta bütün satırlar zaten afişin altındadır.
                if design != .cover { ForEach(looseRows) { row(for: $0) } }
                if hasAddons { addonRows }
            }
            // Kapak'ta satırlar kendi içeriğini kendisi ister.
            .task(id: BlockRequest(id: loadID, design: design, rows: shownRows, refresh: model.lastRefresh)) {
                if design != .cover { await loadBlocks() }
            }
        }
    }

    private struct BlockRequest: Equatable {
        let id: String
        let design: HomeDesign
        let rows: [HomeRow]
        let refresh: Date?
    }

    private func loadBlocks() async {
        let shown = shownRows
        if !model.isChildMode {
            if shown.contains(.standard(.moviesOfToday)) { await load(.moviesOfToday) }
            if shown.contains(.standard(.seriesOfToday)) { await load(.seriesOfToday) }
        }
        guard shown.contains(.standard(.popular)), !Task.isCancelled else { return }
        if let found = await PopularHere.find(shelves.filter { $0.content == .popular }, model) { popular = found }
    }

    private var shownRows: [HomeRow] {
        if isSimple { return HomeRow.simpleRows(hasFavorites: simpleFavorites) }
        let hidden = HomeRow.hidden(from: savedHidden)
        let opened = HomeRow.hidden(from: savedOpened)
        return HomeRow.rows(from: savedRows).filter { $0.isShown(hidden: hidden, opened: opened) }
    }

    private var hasMatchRow: Bool {
        let rows: [HomeRow] = [.standard(.favoriteTeams), .standard(.liveToday), .standard(.popularMatches)]
        return shownRows.contains { rows.contains($0) }
    }

    private var looseRows: [HomeRow] {
        shownRows.filter { if case .standard(let row) = $0 { row.isLoose } else { false } }
    }

    private var recentChannels: [MediaItem] { Array(model.recents.prefix(10)) }

    @ViewBuilder
    private var addonRows: some View {
        hero
        addonShelves(.movie)
        addonShelves(.series)
        ForEach(shelves) { shelf in
            TitleRow(shelf: shelf, titles: rows[shelf.id])
                .task(id: loadID) { await load(shelf) }
        }
    }

    private func refresh() async {
        rows = [:]
        refreshes += 1
        await model.refreshAll()
    }

    /// Boş olmayan raflar, seçilen sırayla.
    private var shownBlocks: [HomeBlock] {
        let filled = shownRows.flatMap { self.blocks(of: $0) }.filter { $0.count > 0 }
        // Listeler gelmeden yalnızca hesap kutusu görünmesin.
        return filled.contains { !$0.items.isEmpty || !$0.platforms.isEmpty } ? filled : []
    }

    private func today(_ shelf: TitleShelf, id: String) -> [HomeBlock] {
        guard !model.isChildMode else { return [] }
        return [HomeBlock(id: id, title: shelf.title, titles: Array((rows[shelf.id] ?? []).prefix(10)), page: .today(shelf))]
    }

    private var accountBlock: HomeBlock {
        let all = model.sources.filter { $0.kind == .xtream }
        return HomeBlock(
            id: HomeRow.standard(.accounts).id, title: tr("Hesap durumu"),
            accounts: accountLimit > 0 ? Array(all.prefix(accountLimit)) : all, refreshes: refreshes, open: { showsAccounts = true })
    }

    private func blocks(of row: HomeRow) -> [HomeBlock] {
        switch row {
        case .standard(.featured): [HomeBlock(id: row.id, title: tr("Ne izlemeli?"), items: Array(suggestions.prefix(12)), page: .featured)]
        case .standard(.platforms): [HomeBlock(id: row.id, title: tr("Platformlar"), platforms: shownPlatforms, page: .platforms)]
        case .standard(.continuing): [HomeBlock(id: row.id, title: tr("İzlemeye devam et"), items: continuingItems, page: .continuing)]
        case .standard(.favoriteChannels): [favorites(.live, id: row.id)]
        case .standard(.favoriteMovies): [favorites(.movie, id: row.id)]
        case .standard(.favoriteSeries): [favorites(.series, id: row.id)]
        case .standard(.newestMovies): [newest(.movie, id: row.id, title: tr("Yeni eklenen filmler"))]
        case .standard(.newestSeries): [newest(.series, id: row.id, title: tr("Yeni eklenen diziler"))]
        // Bölüm adı yalnızca Standart'ta ve Kapak'ta yazar, burada aynı diziler ikinci kez çıkardı.
        case .standard(.newestEpisodes): []
        case .standard(.moviesOfToday): today(.moviesOfToday, id: row.id)
        case .standard(.seriesOfToday): today(.seriesOfToday, id: row.id)
        case .standard(.popular): [HomeBlock(id: row.id, title: tr("Popüler"), items: Array(popular.prefix(20)), page: .popular(popular))]
        case .standard(.accounts): [accountBlock]
        case .standard(.recentChannels):
            [HomeBlock(id: row.id, title: tr("Son izlenen kanallar"), items: recentChannels, page: .recentChannels)]
        case .standard(.nextEpisodes):
            [HomeBlock(id: row.id, title: tr("Sıradaki bölüm"), items: nextEpisodes.map(\.item), page: .nextEpisodes)]
        case .standard(.recentMovies): [recent(.movie, id: row.id)]
        case .standard(.recentSeries): [recent(.series, id: row.id)]
        case .standard(.accountDetails): []
        case .standard(.smartLists), .standard(.wishes), .standard(.reminders), .standard(.recentRadios), .standard(.favoriteRadios),
             .standard(.favoriteTeams), .standard(.liveToday), .standard(.popularMatches): []
        case .standard(.genres):
            (model.catalog(of: .movie)?.genres ?? []).arranged(by: model.order(of: .groups, in: .movie), id: \.genre.rawValue).map {
                HomeBlock(id: HomeBlock.genrePrefix + $0.genre.rawValue, title: $0.genre.shownValue, items: firstItems($0.items), page: .genre($0.genre))
            }
        case .category(let kind, let id):
            (model.catalog(of: kind)?.sections.first { $0.id == id }).map {
                [HomeBlock(id: row.id, title: $0.category.shownName, items: Array($0.items.prefix(12)), page: .category(kind, id))]
            } ?? []
        }
    }

    private func newest(_ kind: MediaKind, id: String, title: String) -> HomeBlock {
        HomeBlock(id: id, title: title, items: firstItems(model.catalog(of: kind)?.newest ?? []), page: .newest(kind))
    }

    private func favorites(_ kind: MediaKind, id: String) -> HomeBlock {
        HomeBlock(id: id, title: favoritesTitle(kind), items: Array(model.favorites.filter { $0.kind == kind }.prefix(12)), page: .favorites(kind))
    }

    private func recent(_ kind: MediaKind, id: String) -> HomeBlock {
        HomeBlock(id: id, title: recentTitle(kind), items: Array(model.recentlyWatched(kind).prefix(12)), page: .recent(kind))
    }

    private func recentTitle(_ kind: MediaKind) -> String {
        kind == .series ? tr("Son izlenen diziler") : tr("Son izlenen filmler")
    }

    private var nextEpisodes: [WatchProgress.Entry] {
        Array(model.continueWatching.filter { $0.item.kind == .series }.prefix(20))
    }

    private func favoritesTitle(_ kind: MediaKind) -> String {
        switch kind {
        case .live: tr("Favori kanalların")
        case .movie: tr("Favori filmlerin")
        case .series: tr("Favori dizilerin")
        }
    }

    /// Aynı dizinin iki bölümü varsa dizi bir kez görünür.
    private var continuingItems: [MediaItem] {
        var known = Set<String>()
        return model.continueWatching.prefix(20).map(\.item).filter { known.insert($0.id).inserted }
    }

    private var shownPlatforms: [Platform] {
        Platform.allCases.filter { !items(of: $0, .series).isEmpty || !items(of: $0, .movie).isEmpty }
    }

    @ViewBuilder
    private func row(for row: HomeRow) -> some View {
        switch row {
        case .standard(.featured): featured
        case .standard(.platforms): platformShelf
        case .standard(.continuing): continueShelf
        case .standard(.favoriteChannels): favoriteChannelShelf
        case .standard(.favoriteMovies): favoriteShelf(.movie, title: tr("Favori filmlerin"))
        case .standard(.favoriteSeries): favoriteShelf(.series, title: tr("Favori dizilerin"))
        case .standard(.newestMovies): newestShelf(.movie, title: tr("Yeni eklenen filmler"))
        case .standard(.newestSeries): newestShelf(.series, title: tr("Yeni eklenen diziler"))
        case .standard(.newestEpisodes):
            let series = firstItems(model.catalog(of: .series)?.newest ?? [])
            if !series.isEmpty { NewEpisodesShelf(series: series) }
        case .standard(.genres): genreShelves
        case .standard(.moviesOfToday): todayShelf(.moviesOfToday)
        case .standard(.seriesOfToday): todayShelf(.seriesOfToday)
        case .standard(.recentChannels): RecentChannelShelf(channels: recentChannels)
        case .standard(.nextEpisodes): nextEpisodeShelf
        case .standard(.recentMovies): recentShelf(.movie)
        case .standard(.recentSeries): recentShelf(.series)
        case .standard(.popular): PopularHere(shelves: shelves.filter { $0.content == .popular }, refreshes: refreshes)
        case .standard(.smartLists): SmartListShelves()
        case .standard(.wishes): WishShelf()
        case .standard(.reminders): ReminderShelf()
        case .standard(.recentRadios): RadioShelf(title: tr("Son dinlenen radyolar"), isFavorites: false)
        case .standard(.favoriteRadios): RadioShelf(title: tr("Favori radyoların"), isFavorites: true)
        case .standard(.favoriteTeams): MatchShelf(kind: .favoriteTeams)
        case .standard(.liveToday): MatchShelf(kind: .today)
        case .standard(.popularMatches): MatchShelf(kind: .popular)
        case .standard(.accounts): AccountShelf(refreshes: refreshes) { showsAccounts = true }
        case .standard(.accountDetails): AccountShelf(refreshes: refreshes, isLarge: true) { showsAccounts = true }
        case .category(let kind, let id): categoryShelf(kind, id)
        }
    }

    /// Hesaplarda olmayanlar da göründüğünden çocuk modunda çıkmaz.
    @ViewBuilder
    private func todayShelf(_ shelf: TitleShelf) -> some View {
        if !model.isChildMode {
            TitleRow(shelf: shelf, titles: rows[shelf.id], isNumbered: true)
                .task(id: loadID) { await load(shelf) }
        }
    }

    /// Hesaplardaki film ve dizilerden her gün değişen öneriler.
    @ViewBuilder
    private var featured: some View {
        TitleMix(title: tr("Ne izlemeli?"), items: suggestions, section: .home) { EmptyView() }
            .padding(.bottom, ShelfStack<EmptyView>.gap)
    }

    private var suggestions: [MediaItem] {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        let addons = model.shownAddons
        func picks(_ kind: MediaKind) -> [MediaItem] {
            let newest = (model.catalog(of: kind)?.newest ?? []).prefix(60)
            guard !newest.isEmpty else { return [] }
            // Gün değişince listenin başka bir yerinden başlar.
            let start = day * 4 % newest.count
            let turned = newest[start...] + newest[..<start]
            return Array(turned.lazy.filter { !isFrom(addons, $0) && model.artworkURL(of: $0) != nil }.prefix(30))
        }
        let films = picks(.movie), series = picks(.series)
        return (0..<30).flatMap { index in [films, series].compactMap { $0.indices.contains(index) ? $0[index] : nil } }
    }

    @ViewBuilder
    private func categoryShelf(_ kind: MediaKind, _ id: String) -> some View {
        if let section = model.catalog(of: kind)?.sections.first(where: { $0.id == id }), !section.items.isEmpty {
            Shelf(title: section.category.shownName) {
                NavigationLink(tr("Tümü"), value: Page.category(kind, id))
            } content: {
                if kind == .live {
                    ForEach(section.items.prefix(12)) { ChannelCard(item: $0) }
                } else {
                    posters(Array(section.items.prefix(12)))
                }
            }
        }
    }

    private var loadID: String { "\(tmdbKey)-\(refreshes)" }

    private func load(_ shelf: TitleShelf) async {
        guard rows[shelf.id] == nil else { return }
        do {
            rows[shelf.id] = try await model.titles.titles(of: shelf)
        } catch {
            // Kaydırılıp ekrandan çıkan sıra, geri gelince yeniden denenir.
            if !Task.isCancelled { rows[shelf.id] = [] }
        }
    }

    private func fromAccounts(_ items: [MediaItem]) -> [MediaItem] {
        let addons = model.shownAddons
        return addons.isEmpty ? items : items.filter { !isFrom(addons, $0) }
    }

    private func isFrom(_ addons: Set<UUID>, _ item: MediaItem) -> Bool {
        item.sourceID.map { addons.contains($0) } ?? false
    }

    /// Sıranın başı. Aynı film birkaç hesapta varsa bir kez görünür.
    private func firstItems(_ items: [MediaItem]) -> [MediaItem] {
        let addons = model.shownAddons
        var names = Set<String>()
        var result: [MediaItem] = []
        for item in items where !isFrom(addons, item) && names.insert(item.name.lowercased()).inserted {
            result.append(item)
            if result.count == 12 { break }
        }
        return result
    }

    /// Hesap yokken, listeler gelirken veya gelemediğinde görünür.
    @ViewBuilder
    private var accountState: some View {
        if model.sources.allSatisfy({ $0.kind == .addon || $0.kind == .site }) {
            ContentUnavailableView {
                Label(tr("Henüz hesap yok"), systemImage: "tv")
            } description: {
                Text(tr("IPTV hesabını ekleyince kanalların, filmlerin ve dizilerin burada görünür."))
            } actions: {
                Button(tr("Hesap ekle")) { showsSettings = true }.mainButton()
            }
        } else if MediaKind.allCases.allSatisfy({ model.catalog(of: $0) == nil }) {
            if MediaKind.allCases.contains(where: { model.isLoading($0) }) {
                ProgressView(tr("Listeler geliyor")).frame(maxWidth: .infinity).padding(.vertical, 60)
            } else if !model.allFailureMessages.isEmpty {
                ContentUnavailableView(
                    tr("Listeler alınamadı"), systemImage: "wifi.slash",
                    description: Text((model.allFailureMessages + [tr("Yeniden denemek için sayfayı aşağı çek.")]).joined(separator: "\n")))
            }
        }
    }

    @ViewBuilder
    private var hero: some View {
        if let shelf = shelves.first {
            let titles = rows[shelf.id]?.filter { $0.backgroundURL != nil } ?? []
            Group {
                if titles.isEmpty {
                    // `task` bağlanacak bir görünüm ister.
                    Color.clear.frame(height: 0)
                } else {
                    TabView {
                        ForEach(titles.prefix(8)) { HeroCard(title: $0) }
                    }
                    .tabViewStyle(.page)
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .padding(.bottom, ShelfStack<EmptyView>.gap)
                }
            }
            .task(id: loadID) { await load(shelf) }
        }
    }

    @ViewBuilder
    private var continueShelf: some View {
        let entries = model.continueWatching
        if !entries.isEmpty {
            Shelf(title: tr("İzlemeye devam et"), accessory: { HistoryTimerMenu() }) {
                ForEach(entries.prefix(20)) { ContinueCard(entry: $0) }
            }
        }
    }

    @ViewBuilder
    private var nextEpisodeShelf: some View {
        let entries = nextEpisodes
        if !entries.isEmpty {
            Shelf(title: tr("Sıradaki bölüm")) { ForEach(entries) { ContinueCard(entry: $0) } }
        }
    }

    @ViewBuilder
    private func recentShelf(_ kind: MediaKind) -> some View {
        let items = Array(model.recentlyWatched(kind).prefix(12))
        if !items.isEmpty {
            Shelf(title: recentTitle(kind)) {
                NavigationLink(tr("Tümü"), value: Page.recent(kind))
            } content: {
                posters(items)
            }
        }
    }

    @ViewBuilder
    private var favoriteChannelShelf: some View {
        let favorites = model.favorites.filter { $0.kind == .live }
        if !favorites.isEmpty {
            Shelf(title: tr("Favori kanalların")) {
                ForEach(favorites) { ChannelCard(item: $0) }
            }
        }
    }

    @ViewBuilder
    private func favoriteShelf(_ kind: MediaKind, title: String) -> some View {
        let favorites = model.favorites.filter { $0.kind == kind }
        if !favorites.isEmpty {
            Shelf(title: title) { posters(favorites) }
        }
    }

    @ViewBuilder
    private func newestShelf(_ kind: MediaKind, title: String) -> some View {
        let items = firstItems(model.catalog(of: kind)?.newest ?? [])
        if !items.isEmpty {
            Shelf(title: title) {
                NavigationLink(tr("Tümü"), value: Page.newest(kind))
            } content: {
                posters(items)
            }
        }
    }

    private func items(of platform: Platform, _ kind: MediaKind) -> [MediaItem] {
        fromAccounts(model.catalog(of: kind)?.platforms.first { $0.platform == platform }?.items ?? [])
    }

    /// Hesapların kategori adlarında geçen platformlar. Hiçbiri geçmiyorsa sıra görünmez.
    @ViewBuilder
    private var platformShelf: some View {
        let found = shownPlatforms
        if !found.isEmpty {
            Shelf(title: tr("Platformlar")) {
                ForEach(found, id: \.self) { platform in
                    NavigationLink(value: Page.platform(platform)) {
                        PlatformCard(platform: platform)
                    }
                    .buttonStyle(.card)
                }
            }
            .task { await PlatformIcons.shared.refresh() }
        }
    }

    private var genreShelves: some View {
        let genres = model.catalog(of: .movie)?.genres ?? []
        return ForEach(genres.arranged(by: model.order(of: .groups, in: .movie), id: \.genre.rawValue)) { group in
            let items = firstItems(group.items)
            if !items.isEmpty {
                Shelf(title: group.genre.shownValue) {
                    NavigationLink(tr("Tümü"), value: Page.genre(group.genre))
                } content: {
                    posters(items)
                }
            }
        }
    }

    private func addonShelves(_ kind: MediaKind) -> some View {
        ForEach(model.addonLists(of: kind)) { list in
            Shelf(title: list.category.name) {
                NavigationLink(tr("Tümü"), value: Page.addonList(kind, list.id))
            } content: {
                posters(Array(list.items.prefix(12)))
            }
        }
    }

    private func posters(_ items: [MediaItem]) -> some View {
        ForEach(items) { PosterCell(item: $0).posterWidth() }
    }
}

/// Bütün platformlar.
private struct PlatformGrid: View {
    let platforms: [Platform]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12, alignment: .top)], spacing: 18) {
                ForEach(platforms, id: \.self) { platform in
                    NavigationLink(value: HomeView.Page.platform(platform)) { PlatformCard(platform: platform) }.buttonStyle(.card)
                }
            }
            .padding()
        }
        .navigationTitle(tr("Platformlar"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Bir platformun hesaplardaki dizi ve filmleri.
private struct PlatformPage: View {
    let platform: Platform
    let series: [MediaItem]
    let films: [MediaItem]
    @State private var showsFilms = false

    var body: some View {
        let hasBoth = !series.isEmpty && !films.isEmpty
        CategoryView(title: platform.rawValue, items: showsFilms || series.isEmpty ? films : series)
            .safeAreaInset(edge: .top, spacing: 0) {
                if hasBoth {
                    Picker(tr("Bölüm"), selection: $showsFilms) {
                        Text(tr("Diziler")).tag(false)
                        Text(tr("Filmler")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.bar)
                }
            }
    }
}

/// Platformun kendi simgesi, altında adı. Simgesi yoksa kartta yalnızca adı yazar.
private struct PlatformCard: View {
    let platform: Platform

    var body: some View {
        VStack(spacing: 8) {
            AsyncImage(url: PlatformIcons.shared.urls[platform.rawValue], transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Text(platform.rawValue)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.secondarySystemBackground))
                }
            }
            .frame(width: 92, height: 92)
            .cardShape(22)
            .accessibilityHidden(true)
            Text(platform.rawValue).font(.footnote.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1)
        }
        .frame(width: 96)
    }
}

private struct HeroCard: View {
    let title: TitleInfo

    var body: some View {
        NavigationLink(value: title) {
            Color.clear
                .overlay {
                    AsyncImage(url: title.backgroundURL) { $0.resizable().scaledToFill() } placeholder: { Color(.secondarySystemBackground) }
                }
                .clipped()
                .overlay(alignment: .bottom) {
                    VStack(spacing: 10) {
                        Text(title.name).font(.largeTitle.bold()).multilineTextAlignment(.center).lineLimit(2)
                        HStack(spacing: 10) {
                            if let year = title.year { Text(String(year)) }
                            RatingLabel(info: title)
                        }
                        .font(.subheadline)
                        if let plot = title.plot {
                            Text(plot).font(.subheadline).foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.center)
                        }
                    }
                    .padding(.horizontal, 24)
                    // Alttaki sayfa noktalarına yer kalır.
                    .padding(.bottom, 48)
                    .padding(.top, 90)
                    .frame(maxWidth: .infinity)
                    .background(
                        LinearGradient(colors: [.clear, Color(.systemBackground)], startPoint: .top, endPoint: .center))
                }
        }
        .buttonStyle(.card)
    }
}

/// Simgeli başlığı ve "tümünü gör" oku olan afiş sırası. Yüklenemeyen sıra gizlenir.
private struct TitleRow: View {
    let shelf: TitleShelf
    let titles: [TitleInfo]?
    /// Sıra numarası afişin üstünde büyük yazar.
    var isNumbered = false

    var body: some View {
        if titles?.isEmpty != true {
            Shelf(title: isNumbered ? shelf.title : "\(shelf.emoji) \(shelf.title)") {
                NavigationLink(value: shelf) {
                    Image(systemName: "chevron.right").font(.footnote.bold())
                }
                .accessibilityLabel(tr("\(shelf.title), tümünü gör"))
            } content: {
                if let titles, isNumbered {
                    ForEach(Array(titles.prefix(10).enumerated()), id: \.element.id) { place in
                        TitleCard(title: place.element, number: place.offset + 1).posterWidth()
                    }
                } else if let titles {
                    ForEach(titles.prefix(20)) { TitleCard(title: $0).posterWidth() }
                } else {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 16).fill(.fill.quaternary).frame(height: 248).posterWidth()
                    }
                }
            }
        }
    }
}

private struct ContinueCard: View {
    @Environment(AppModel.self) private var model
    let entry: WatchProgress.Entry

    var body: some View {
        NavigationLink(value: entry.item) {
            VStack(alignment: .leading, spacing: 4) {
                Color.clear
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { Artwork(item: entry.item) }
                    .overlay(alignment: .bottom) {
                        if !entry.isFinished { ProgressView(value: entry.fraction).padding(8) }
                    }
                    .cardShape()
                Text(entry.item.shownName).font(.subheadline).lineLimit(1).padding(.top, 4)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .posterWidth()
        }
        .buttonStyle(.card)
        .contextMenu {
            Button(tr("Bu sıradan kaldır"), systemImage: "xmark") {
                model.updateProgress { $0.dismiss(entry.item) }
            }
        }
    }

    private var detail: String {
        if entry.isFinished, let next = entry.next { return tr("Sıradaki: \(next.text)") }
        let minutes = Int((entry.length - entry.position) / 60)
        return [entry.episode?.text, tr("\(minutes) dk kaldı")].compactMap { $0 }.joined(separator: " · ")
    }
}

extension WatchProgress.EpisodeMark {
    var text: String { "S\(season) B\(number)" }
}

/// Bir sıranın tamamı. Film veya dizi ve sıra buradan değiştirilir, aşağı indikçe devamı gelir.
struct ShelfView: View {
    @Environment(AppModel.self) private var model
    @State var shelf: TitleShelf
    @State private var titles: [TitleInfo] = []
    @State private var page = 0
    @State private var isFinished = false
    @State private var failure: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
                ForEach(titles) { TitleCard(title: $0) }
            }
            .padding(.horizontal)
            if let failure {
                VStack(spacing: 12) {
                    Text(failure)
                    Button(tr("Yeniden dene")) { self.failure = nil }
                }
                .padding()
            } else if isFinished, titles.isEmpty {
                ContentUnavailableView(tr("Bu sırada içerik yok"), systemImage: "film")
            } else if !isFinished {
                // Sayfa değiştikçe görev yeniden başlar ve sonraki sayfayı ister.
                LazyVStack { ProgressView().padding().task(id: "\(shelf.id)-\(page)") { await loadNext() } }
            }
        }
        .safeAreaInset(edge: .top) { filters }
        .navigationTitle(shelf.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var choices: [TitleShelf] {
        let options = options(for: shelf.kind)
        return options.contains(shelf) ? options : [shelf] + options
    }

    private func options(for kind: MediaKind) -> [TitleShelf] {
        TitleShelf.choices(
            for: kind, hasTMDBKey: model.titles.hasTMDBKey, year: Calendar.current.component(.year, from: .now))
    }

    private var filters: some View {
        HStack {
            Picker(tr("Tür"), selection: Binding(get: { shelf.kind }, set: { kind in
                let options = self.options(for: kind)
                if let match = options.first(where: { $0.content == shelf.content }) ?? options.first { open(match) }
            })) {
                Text(tr("Film")).tag(MediaKind.movie)
                Text(tr("Dizi")).tag(MediaKind.series)
            }
            .pickerStyle(.segmented)
            Picker(tr("Sıra"), selection: Binding(get: { shelf }, set: { open($0) })) {
                ForEach(choices) { Text("\($0.emoji) \($0.title)").tag($0) }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func open(_ shelf: TitleShelf) {
        titles = []
        page = 0
        isFinished = false
        failure = nil
        self.shelf = shelf
    }

    private func loadNext() async {
        let requested = shelf
        do {
            let next = try await model.titles.titles(of: requested, page: page)
            guard requested == shelf, !Task.isCancelled else { return }
            let known = Set(titles.map(\.id))
            let new = next.filter { !known.contains($0.id) }
            titles += new
            if new.isEmpty { isFinished = true } else { page += 1 }
        } catch {
            if !Task.isCancelled { failure = error.userMessage }
        }
    }
}

/// Hesapları ana sayfadan açıp kapatır, profil değiştirir. Hesap yokken görünmez.
private struct AccountMenu: View {
    @Environment(AppModel.self) private var model
    @State private var profiles = Profiles.shared
    let add: () -> Void
    let manage: () -> Void

    var body: some View {
        let accounts = model.sources.filter { $0.kind != .addon && $0.kind != .site }
        if !accounts.isEmpty {
            Menu(tr("Hesaplar"), systemImage: "person.2") {
                Section(tr("Listelerde göster")) {
                    ForEach(accounts) { source in
                        let isShown = model.isShown(source)
                        Toggle(source.name, isOn: Binding(get: { isShown }, set: { model.setShown($0, source) }))
                            .disabled(isShown && !model.canHideMore)
                            .menuActionDismissBehavior(.disabled)
                    }
                }
                if profiles.all.count > 1 { profileMenu }
                Button(tr("Hesapları yönet"), systemImage: "slider.horizontal.3", action: manage)
                Button(tr("Hesap ekle"), systemImage: "plus", action: add)
            }
            .toggleStyle(.automatic)
        }
    }

    private var profileMenu: some View {
        Menu(tr("Profil: \(profiles.active.name)"), systemImage: "person.crop.circle") {
            ForEach(profiles.all) { profile in
                let isOpen = profile.id == profiles.activeID
                Toggle("\(profile.emoji) \(profile.name)", isOn: Binding(get: { isOpen }, set: { _ in
                    if !isOpen { model.openProfile(profile.id) }
                }))
            }
        }
    }
}

/// Ana sayfanın üstündeki hesap düğmeleri. Dokununca hesabın içeriği listelerde görünür ya da gizlenir.
private struct AccountCapsules: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let accounts = model.sources.filter { $0.kind != .addon && $0.kind != .site }
        if accounts.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(accounts) { capsule($0) } }
                    .padding(.horizontal)
                    .padding(.vertical, 6)
            }
        }
    }

    private func capsule(_ source: Source) -> some View {
        let isShown = model.isShown(source)
        return Button { model.setShown(!isShown, source) } label: {
            Label(source.name, systemImage: isShown ? "checkmark.circle.fill" : "circle")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glass(in: .capsule)
        .opacity(isShown ? 1 : 0.6)
        // Son görünen hesap gizlenemez.
        .disabled(isShown && !model.canHideMore)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}
