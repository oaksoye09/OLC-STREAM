import StreamCore
import SwiftUI

/// Maçlar yalnızca Spor sekmesinde görünür. Takım seçilmişse widget ve bildirim için ana sayfadan da yenilenir,
/// açılışı yavaşlatmasın diye listelerden sonra. Ayrı durur: sekme değişince ana sayfa yeniden kurulmaz.
private struct MatchRefresh: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.isTabVisible) private var isTabVisible

    func body(content: Content) -> some View {
        content.task(id: isTabVisible) {
            guard isTabVisible, !SportsModel.shared.teams.isEmpty else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await SportsModel.shared.refresh()
            await SportsModel.shared.findChannels(in: model)
        }
    }
}

/// Hesaplardaki kanal, film ve diziler. Tanıtım ve eklenti sıraları yalnızca açık bir eklenti varken eklenir.
struct HomeView: View {
    private enum Page: Hashable {
        case library
        case calendar
        case suggestions
        case newest(MediaKind)
        case genre(Genre)
        case platform(Platform)
        case addonList(MediaKind, String)
        case category(MediaKind, String)
    }

    @Environment(AppModel.self) private var model
    @AppStorage(MainTab.storageKey) private var savedTabs = ""
    @AppStorage(HomeRow.storageKey) private var savedRows = ""
    @AppStorage(HomeRow.hiddenKey) private var savedHidden = ""
    @AppStorage(AppModel.tmdbKey) private var tmdbKey = ""
    @State private var rows: [TitleShelf.ID: [TitleInfo]] = [:]
    /// Aşağı çekilince artar ve bütün sıraları yeniden ister.
    @State private var refreshes = 0
    @State private var showsSettings = false
    @State private var showsAccounts = false

    private var shelves: [TitleShelf] {
        TitleShelf.all(hasTMDBKey: model.titles.hasTMDBKey, year: Calendar.current.component(.year, from: .now))
    }

    private var hasAddons: Bool { !model.shownAddons.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    accountState
                    let hidden = HomeRow.hidden(from: savedHidden)
                    ForEach(HomeRow.rows(from: savedRows).filter { !hidden.contains($0.id) }) { row(for: $0) }
                    if hasAddons {
                        hero
                        addonShelves(.movie)
                        addonShelves(.series)
                        ForEach(shelves) { shelf in
                            TitleRow(shelf: shelf, titles: rows[shelf.id])
                                .task(id: loadID) { await load(shelf) }
                        }
                    }
                }
                .padding(.vertical)
            }
            .refreshable {
                rows = [:]
                refreshes += 1
                await model.refreshAll()
            }
            .weatherOnTop()
            .navigationTitle("Ana sayfa")
            .navigationBarTitleDisplayMode(.inline)
            // Düğmelerden yer kalmayınca "Ana..." diye kesiliyordu, adı alt çubukta da yazıyor.
            .toolbar {
                ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: Page.suggestions) { Label("Ne izlesem?", systemImage: "wand.and.stars") }
                }
                // Keşfet sekme çubuğunda değilse buradan açılır.
                if !MainTab.tabs(from: savedTabs).contains(.discover) {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Keşfet", systemImage: MainTab.discover.symbol) { AppLinks.shared.requestsDiscover = true }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink(value: Page.calendar) { Label("Takvim", systemImage: "calendar") }
                    NavigationLink(value: Page.library) { Label("Kitaplık", systemImage: "books.vertical") }
                    AccountMenu { showsAccounts = true }
                    Button("Ayarlar", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .mediaDestinations()
            .sportsDestinations()
            .navigationDestination(for: TitleShelf.self) { ShelfView(shelf: $0) }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .library: CollectionView()
                case .calendar: CalendarView()
                case .suggestions: SuggestionsView()
                case .newest(let kind):
                    CategoryView(title: "Yeni eklenenler", items: fromAccounts(model.catalog(of: kind)?.newest ?? []))
                case .genre(let genre):
                    CategoryView(
                        title: genre.rawValue,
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
        .transformEnvironment(\.isTabVisible) { if showsSettings || showsAccounts { $0 = false } }
        .sheet(isPresented: $showsSettings) { AccountsView() }
        .sheet(isPresented: $showsAccounts) {
            NavigationStack {
                AccountListView().toolbar { Button("Bitti") { showsAccounts = false } }
            }
            .modifier(MenuTint())
        }
        // Anahtar eklenince bütün sıralar Türkçe kaynaktan yeniden gelir.
        .onChange(of: tmdbKey) { rows = [:] }
        .task {
            await model.loadAllIfNeeded()
        }
        .modifier(MatchRefresh())
    }

    @ViewBuilder
    private func row(for row: HomeRow) -> some View {
        switch row {
        case .standard(.featured): featured
        case .standard(.platforms): platformShelf
        case .standard(.continuing): continueShelf
        case .standard(.favoriteChannels): favoriteChannelShelf
        case .standard(.favoriteMovies): favoriteShelf(.movie, title: "Favori filmlerin")
        case .standard(.favoriteSeries): favoriteShelf(.series, title: "Favori dizilerin")
        case .standard(.newestMovies): newestShelf(.movie, title: "Yeni eklenen filmler")
        case .standard(.newestSeries): newestShelf(.series, title: "Yeni eklenen diziler")
        case .standard(.newestEpisodes):
            let series = firstItems(model.catalog(of: .series)?.newest ?? [])
            if !series.isEmpty { NewEpisodesShelf(series: series) }
        case .standard(.genres): genreShelves
        case .category(let kind, let id): categoryShelf(kind, id)
        }
    }

    /// Hesaplardaki film ve dizilerden her gün değişen öneriler.
    @ViewBuilder
    private var featured: some View {
        TitleMix(title: "Ne izlemeli?", items: suggestions, section: .home) { EmptyView() }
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
            Shelf(title: section.category.name) {
                NavigationLink("Tümü", value: Page.category(kind, id))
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
                Label("Henüz hesap yok", systemImage: "tv")
            } description: {
                Text("IPTV hesabını ekleyince kanalların, filmlerin ve dizilerin burada görünür.")
            } actions: {
                Button("Hesap ekle") { showsSettings = true }.mainButton()
            }
        } else if MediaKind.allCases.allSatisfy({ model.catalog(of: $0) == nil }) {
            if MediaKind.allCases.contains(where: { model.isLoading($0) }) {
                ProgressView("Listeler geliyor").frame(maxWidth: .infinity).padding(.vertical, 60)
            } else if !model.allFailureMessages.isEmpty {
                ContentUnavailableView(
                    "Listeler alınamadı", systemImage: "wifi.slash",
                    description: Text((model.allFailureMessages + ["Yeniden denemek için sayfayı aşağı çek."]).joined(separator: "\n")))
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
                }
            }
            .task(id: loadID) { await load(shelf) }
        }
    }

    @ViewBuilder
    private var continueShelf: some View {
        let entries = model.continueWatching
        if !entries.isEmpty {
            Shelf(title: "İzlemeye devam et", accessory: { HistoryTimerMenu() }) {
                ForEach(entries.prefix(20)) { ContinueCard(entry: $0) }
            }
        }
    }

    @ViewBuilder
    private var favoriteChannelShelf: some View {
        let favorites = model.favorites.filter { $0.kind == .live }
        if !favorites.isEmpty {
            Shelf(title: "Favori kanalların") {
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
                NavigationLink("Tümü", value: Page.newest(kind))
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
        let found = Platform.allCases.filter { platform in
            !items(of: platform, .series).isEmpty || !items(of: platform, .movie).isEmpty
        }
        if !found.isEmpty {
            Shelf(title: "Platformlar") {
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
                Shelf(title: group.genre.rawValue) {
                    NavigationLink("Tümü", value: Page.genre(group.genre))
                } content: {
                    posters(items)
                }
            }
        }
    }

    private func addonShelves(_ kind: MediaKind) -> some View {
        ForEach(model.addonLists(of: kind)) { list in
            Shelf(title: list.category.name) {
                NavigationLink("Tümü", value: Page.addonList(kind, list.id))
            } content: {
                posters(Array(list.items.prefix(12)))
            }
        }
    }

    private func posters(_ items: [MediaItem]) -> some View {
        ForEach(items) { PosterCell(item: $0).posterWidth() }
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
                    Picker("Bölüm", selection: $showsFilms) {
                        Text("Diziler").tag(false)
                        Text("Filmler").tag(true)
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

    var body: some View {
        if titles?.isEmpty != true {
            Shelf(title: "\(shelf.emoji) \(shelf.title)") {
                NavigationLink(value: shelf) {
                    Image(systemName: "chevron.right").font(.footnote.bold())
                }
                .accessibilityLabel("\(shelf.title), tümünü gör")
            } content: {
                if let titles {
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
                Text(entry.item.name).font(.subheadline).lineLimit(1).padding(.top, 4)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .posterWidth()
        }
        .buttonStyle(.card)
        .contextMenu {
            Button("Bu sıradan kaldır", systemImage: "xmark") {
                model.updateProgress { $0.dismiss(entry.item) }
            }
        }
    }

    private var detail: String {
        if entry.isFinished, let next = entry.next { return "Sıradaki: \(next.text)" }
        let minutes = Int((entry.length - entry.position) / 60)
        return [entry.episode?.text, "\(minutes) dk kaldı"].compactMap { $0 }.joined(separator: " · ")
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
                    Button("Yeniden dene") { self.failure = nil }
                }
                .padding()
            } else if isFinished, titles.isEmpty {
                ContentUnavailableView("Bu sırada içerik yok", systemImage: "film")
            } else if !isFinished {
                // Sayfa değiştikçe görev yeniden başlar ve sonraki sayfayı ister.
                LazyVStack { ProgressView().padding().task(id: "\(shelf.id)-\(page)") { await loadNext() } }
            }
        }
        .safeAreaInset(edge: .top) { filters }
        .navigationTitle(shelf.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var choices: [TitleShelf] { options(for: shelf.kind) }

    private func options(for kind: MediaKind) -> [TitleShelf] {
        TitleShelf.choices(
            for: kind, hasTMDBKey: model.titles.hasTMDBKey, year: Calendar.current.component(.year, from: .now))
    }

    private var filters: some View {
        HStack {
            Picker("Tür", selection: Binding(get: { shelf.kind }, set: { kind in
                let options = self.options(for: kind)
                if let match = options.first(where: { $0.content == shelf.content }) ?? options.first { open(match) }
            })) {
                Text("Film").tag(MediaKind.movie)
                Text("Dizi").tag(MediaKind.series)
            }
            .pickerStyle(.segmented)
            Picker("Sıra", selection: Binding(get: { shelf }, set: { open($0) })) {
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

/// Hesapları ana sayfadan açıp kapatır. Tek hesap varken görünmez.
private struct AccountMenu: View {
    @Environment(AppModel.self) private var model
    let manage: () -> Void

    var body: some View {
        let accounts = model.sources.filter { $0.kind != .addon && $0.kind != .site }
        if accounts.count > 1 {
            Menu("Hesaplar", systemImage: "person.2") {
                Section("Listelerde göster") {
                    ForEach(accounts) { source in
                        let isShown = model.isShown(source)
                        Toggle(source.name, isOn: Binding(get: { isShown }, set: { model.setShown($0, source) }))
                            .disabled(isShown && !model.canHideMore)
                    }
                }
                Button("Hesapları yönet", systemImage: "slider.horizontal.3", action: manage)
            }
            .toggleStyle(.automatic)
            .menuActionDismissBehavior(.disabled)
        }
    }
}
