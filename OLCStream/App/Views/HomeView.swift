import StreamCore
import SwiftUI

/// Hesaplardaki kanal, film ve diziler. Tanıtım ve eklenti sıraları yalnızca açık bir eklenti varken eklenir.
struct HomeView: View {
    private enum Page: Hashable {
        case library
        case calendar
        case recents
        case newest(MediaKind)
        case genre(Genre)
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
            .navigationTitle("Ana sayfa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Keşfet sekme çubuğunda değilse buradan açılır.
                if !MainTab.tabs(from: savedTabs).contains(.discover) {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Keşfet", systemImage: MainTab.discover.symbol) { AppLinks.shared.requestsDiscover = true }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink("Tara", value: Scan.everything)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink(value: Page.calendar) { Label("Takvim", systemImage: "calendar") }
                    NavigationLink(value: Page.library) { Label("Kitaplık", systemImage: "books.vertical") }
                    Button("Ayarlar", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .mediaDestinations()
            .navigationDestination(for: TitleShelf.self) { ShelfView(shelf: $0) }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .library: CollectionView()
                case .calendar: CalendarView()
                case .recents: CategoryView(title: "Son izlenen kanallar", items: model.recents)
                case .newest(let kind):
                    CategoryView(title: "Yeni eklenenler", items: fromAccounts(model.catalog(of: kind)?.newest ?? []))
                case .genre(let genre):
                    CategoryView(
                        title: genre.rawValue,
                        items: fromAccounts(model.catalog(of: .movie)?.genres.first { $0.genre == genre }?.items ?? []))
                case .category(let kind, let id):
                    let section = model.catalog(of: kind)?.sections.first { $0.id == id }
                    CategoryView(title: section?.category.name ?? "", items: section?.items ?? [])
                case .addonList(let kind, let id):
                    let list = model.addonLists(of: kind).first { $0.id == id }
                    CategoryView(title: list?.category.name ?? "", items: list?.items ?? [])
                }
            }
        }
        .sheet(isPresented: $showsSettings) { AccountsView() }
        // Anahtar eklenince bütün sıralar Türkçe kaynaktan yeniden gelir.
        .onChange(of: tmdbKey) { rows = [:] }
        .task {
            for kind in MediaKind.allCases { await model.loadIfNeeded(kind) }
        }
    }

    @ViewBuilder
    private func row(for row: HomeRow) -> some View {
        switch row {
        case .standard(.featured): featured
        case .standard(.categories): HomeCategories(value: Page.category)
        case .standard(.boxes): boxes
        case .standard(.onAir): OnAirFilms(allowsPreview: false)
        case .standard(.continuing): continueShelf
        case .standard(.recents): recentShelf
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
        let items = suggestions
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Ne izlemeli?").font(.title2.bold()).padding(.horizontal).accessibilityAddTraits(.isHeader)
                TabView {
                    ForEach(items) { FeaturedCard(item: $0) }
                }
                .tabViewStyle(.page)
                .aspectRatio(1, contentMode: .fit)
            }
        }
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
            return Array(turned.lazy.filter { !isFrom(addons, $0) && model.artworkURL(of: $0) != nil }.prefix(4))
        }
        let films = picks(.movie), series = picks(.series)
        return (0..<4).flatMap { index in [films, series].compactMap { $0.indices.contains(index) ? $0[index] : nil } }
    }

    @ViewBuilder
    private var boxes: some View {
        if MediaKind.allCases.contains(where: { model.catalog(of: $0) != nil }) {
            HStack(spacing: 12) {
                ForEach(MediaKind.allCases, id: \.self) { kind in
                    Button { AppLinks.shared.requestedTab = kind } label: {
                        VStack(spacing: 6) {
                            Image(systemName: kind.symbol).font(.title2).foregroundStyle(.tint).frame(height: 30)
                            Text(kind.title).font(.subheadline.weight(.medium))
                            Text(count(of: kind), format: .number).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 22))
                    }
                    .buttonStyle(.card)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal)
        }
    }

    private func count(of kind: MediaKind) -> Int {
        model.catalog(of: kind)?.sections.reduce(0) { $0 + $1.items.count } ?? 0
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
            Shelf(title: "İzlemeye devam et") {
                ForEach(entries.prefix(20)) { ContinueCard(entry: $0) }
            }
        }
    }

    @ViewBuilder
    private var recentShelf: some View {
        if !model.recents.isEmpty {
            Shelf(title: "Son izlenen kanallar") {
                NavigationLink("Tümü", value: Page.recents)
            } content: {
                ForEach(model.recents.prefix(12)) { channel in
                    ChannelCard(item: channel)
                        .overlay(alignment: .topTrailing) {
                            Button("\(channel.name) kanalını listeden çıkar", systemImage: "xmark") {
                                withAnimation { model.removeRecent(channel) }
                            }
                            .labelStyle(.iconOnly)
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(.black.opacity(0.55), in: .circle)
                            .frame(width: 40, height: 40)
                            .contentShape(.rect)
                            .offset(x: 6, y: -6)
                        }
                }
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

/// Hesaplardaki kategoriler, film, dizi ve canlı arasında geçişli. İlk sekizi görünür, kalanı düğmeyle açılır.
private struct HomeCategories<Value: Hashable>: View {
    @Environment(AppModel.self) private var model
    @AppStorage("anaSayfaKategoriTuru") private var kind = MediaKind.movie
    @State private var showsAll = false
    let value: (MediaKind, String) -> Value

    var body: some View {
        let kinds = MediaKind.allCases.filter { !sections(of: $0).isEmpty }
        if !kinds.isEmpty {
            let shown = kinds.contains(kind) ? kind : kinds[0]
            let sections = sections(of: shown)
            VStack(alignment: .leading, spacing: 14) {
                Text("IPTV kategorilerin").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if kinds.count > 1 {
                    Picker("Tür", selection: Binding(get: { shown }, set: { kind = $0; showsAll = false })) {
                        ForEach(kinds, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(showsAll ? sections : Array(sections.prefix(8))) { section in
                        NavigationLink(value: value(shown, section.id)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(section.category.name)
                                    .font(.subheadline.weight(.medium))
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2, reservesSpace: true)
                                Text(section.items.count, format: .number).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
                        }
                        .buttonStyle(.card)
                    }
                }
                if sections.count > 8 {
                    Button(showsAll ? "Daha az göster" : "Bütün kategoriler (\(sections.count))") {
                        withAnimation { showsAll.toggle() }
                    }
                    .glassButton()
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal)
        }
    }

    private func sections(of kind: MediaKind) -> [Catalog.Section] {
        let addons = model.shownAddons
        return (model.catalog(of: kind)?.sections ?? [])
            .filter { section in
                addons.isEmpty || section.items.contains { item in item.sourceID.map { !addons.contains($0) } ?? true }
            }
            .arranged(by: model.order(of: .categories, in: kind), id: \.category.id)
    }
}

private struct FeaturedCard: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        NavigationLink(value: item) {
            ZStack(alignment: .bottom) {
                Color.clear.overlay { Artwork(item: item).blur(radius: 30) }.clipped()
                VStack(spacing: 10) {
                    Artwork(item: item).aspectRatio(2 / 3, contentMode: .fit).cardShape()
                    Text(item.name).font(.headline).lineLimit(1).foregroundStyle(.white).shadow(radius: 4)
                }
                .padding(.top, 16)
                // Sayfa noktalarına yer kalır.
                .padding(.bottom, 44)
            }
        }
        .buttonStyle(.plain)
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
