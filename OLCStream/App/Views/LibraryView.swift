import StreamCore
import SwiftUI

/// Bir bölümün (canlı, film, dizi) kategorileri ve araması.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    let kind: MediaKind
    @AppStorage(LiveSettings.opening) private var opening = LiveOpening.home
    @AppStorage(LiveSettings.startsChannel) private var startsChannel = true
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""
    @State private var path = NavigationPath()
    @State private var hasOpened = false
    @State private var query = ""
    @State private var showsAccounts = false
    @State private var showsAddSource = false
    @State private var showsArrange = false
    /// Canlı'nın ilk sayfasında, listenin üstünde kanal açık mı.
    @State private var showsPlayer = false
    @State private var screen = ScreenShape.shared
    @Environment(\.isTabVisible) private var isTabVisible
    @Environment(RadioPlayer.self) private var radio

    /// Yan çevrilince kanal bütün ekranı kaplar, arama alanı ve sayfa adı kalkar.
    private var isCovered: Bool { showsPlayer && screen.isLandscape }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .weatherOnTop(above: kind.title, hidesTitle: showsPlayer, isHidden: isCovered)
                .mediaDestinations()
                .navigationDestination(for: MultiScreen.self) { _ in MultiScreenView() }
                .toolbar {
                    CategoryLockButton()
                    accountMenu
                }
        }
        .sheet(isPresented: $showsAccounts) { AccountsView() }
        .sheet(isPresented: $showsAddSource) { AddSourceView() }
        .task { await model.loadIfNeeded(kind) }
    }

    /// Hesapların içeriği tek dokunuşla gizlenir veya gösterilir.
    @ViewBuilder
    private var accountMenu: some View {
        // Yalnızca IPTV hesapları. Ötekiler Ayarlar'da kendi sayfalarından açılıp kapanır.
        let accounts = model.sources.filter { ![.addon, .site, .plex, .mediaServer].contains($0.kind) }
        if accounts.count > 1 {
            Menu("Hesaplar", systemImage: "person.crop.circle") {
                Section("Gösterilen hesaplar") {
                    ForEach(accounts) { source in
                        Toggle(
                            source.name,
                            isOn: Binding(get: { model.isShown(source) }, set: { model.setShown($0, source) })
                        )
                        .disabled(model.isShown(source) && !model.canHideMore)
                    }
                }
                .menuActionDismissBehavior(.disabled)
                // Menüde anahtar değil onay işareti görünür.
                .toggleStyle(.automatic)
                Button("Hesapları yönet", systemImage: "gearshape") { showsAccounts = true }
                Button("Hesap ekle", systemImage: "plus") { showsAddSource = true }
            }
        } else {
            Button("Hesaplar", systemImage: "person.crop.circle") { showsAccounts = true }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.supports(kind) {
            loadedContent
        } else if !model.sources.isEmpty {
            ContentUnavailableView(
                "Bu bölüm için Xtream hesabı gerekli", systemImage: kind.symbol,
                description: Text("Eklediğin M3U listesindeki her şey Canlı sekmesinde."))
        } else if kind == .live {
            ScrollView {
                VStack(spacing: 32) {
                    FreeTelevision()
                    addAccountPrompt
                }
                .padding(.vertical)
            }
        } else {
            addAccountPrompt
        }
    }

    private var addAccountPrompt: some View {
        ContentUnavailableView {
            Label("Hesabını ekle", systemImage: "person.badge.plus")
        } description: {
            Text("Diğer yayınlar kendi Xtream hesabından, M3U listenden veya eklentinden gelir.")
        } actions: {
            Button("Hesap ekle") { showsAddSource = true }
                .mainButton()
        }
    }

    @ViewBuilder
    private var loadedContent: some View {
        switch model.state(of: kind) {
        case .idle, .loading:
            ProgressView("Yükleniyor")
        case .failed(let message):
            ContentUnavailableView {
                Label("Yüklenemedi", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Yeniden dene") { Task { await model.load(kind) } }
                    .mainButton()
            }
        case .loaded(let catalog):
            catalogPage(catalog)
                .onAppear { openLive(catalog) }
                .topSearch(text: $query, prompt: "\(kind.title) ara", isHidden: isCovered)
                .refreshable { await model.load(kind) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Sırala", systemImage: "arrow.up.arrow.down") { showsArrange = true }
                    }
                    if !catalog.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) { NavigationLink("Tara", value: Scan(kind: kind)) }
                    }
                    if kind == .live {
                        ToolbarItem(placement: .topBarLeading) {
                            NavigationLink(value: MultiScreen()) { Label("Çoklu ekran", systemImage: "rectangle.split.2x2") }
                        }
                    }
                }
                .sheet(isPresented: $showsArrange) { ArrangeView(kind: kind, catalog: catalog, model: model) }
        }
    }

    /// Canlı'ya geçince kanal beklemeden listenin üstünde açılır.
    @ViewBuilder
    private func catalogPage(_ catalog: Catalog) -> some View {
        let list = CatalogList(kind: kind, catalog: catalog, query: query)
        if kind == .live, !catalog.isEmpty {
            list.modifier(
                ChannelsHere(
                    title: kind.title, first: startsByItself ? firstChannel(catalog) : nil,
                    root: .init(isActive: isTabVisible && path.isEmpty, showsPlayer: $showsPlayer)))
        } else {
            list
        }
    }

    /// Çalan radyo ve küçük pencere, sekmeye uğrayınca kesilmez. Açılışta başka sayfaya gidilecekse burada yayın başlamaz.
    private var startsByItself: Bool {
        startsChannel && !radio.isOn && !FloatingTour.shared.isOn && (hasOpened || opening == .home)
    }

    /// En son izlenen kanal, yoksa listenin ilk kanalı.
    private func firstChannel(_ catalog: Catalog) -> MediaItem? {
        if let last = model.recents.first(where: { catalog.section(containing: $0) != nil }) { return last }
        let groups = catalog.liveSections.arranged(by: model.order(of: .groups, in: .live), id: \.group.rawValue)
        return groups.first { $0.group != .radio }?.sections.first { !$0.items.isEmpty }?.items.first
    }

    /// Uygulama açılınca ayarda seçilen yere gider. Orası boşsa ana ekranda kalır.
    private func openLive(_ catalog: Catalog) {
        guard kind == .live, !hasOpened else { return }
        hasOpened = true
        var channels: [MediaItem] = []
        switch opening {
        case .home:
            return
        case .lastCategory:
            guard let section = catalog.section(id: lastCategory) else { return }
            path.append(section.category)
            channels = section.items
        case .firstCategory:
            // Kullanıcının verdiği sıradaki ilk dolu kategori.
            let sections = catalog.sections.arranged(by: model.order(of: .categories, in: .live), id: \.category.id)
            guard let section = sections.first(where: { !$0.items.isEmpty }) else { return }
            path.append(section.category)
            channels = section.items
        case .lastChannel:
            guard !model.recents.isEmpty else { return }
            path.append(LiveList.recents)
            channels = model.recents
        case .favorites:
            channels = model.favorites.filter { $0.kind == .live }
            guard !channels.isEmpty else { return }
            path.append(LiveList.favorites)
        }
        guard startsChannel else { return }
        let known = Set(channels.map(\.id))
        if let channel = model.recents.first(where: { known.contains($0.id) }) ?? channels.first {
            path.append(channel)
        }
    }
}

private enum LiveList: Hashable {
    case recents
    case favorites
}

private struct CatalogList: View {
    private struct Newest: Hashable {}

    @Environment(AppModel.self) private var model
    let kind: MediaKind
    let catalog: Catalog
    let query: String
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""

    private var sections: [Catalog.Section] {
        arranged(catalog.sections)
    }

    private func arranged(_ sections: [Catalog.Section]) -> [Catalog.Section] {
        sections.arranged(by: model.order(of: .categories, in: kind), id: \.category.id)
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        if isSearching {
            let results = catalog.oncePerTitle(catalog.search(query))
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List(results) { MediaRow(item: $0) }
                    .listStyle(.insetGrouped)
            }
        } else if catalog.isEmpty {
            ContentUnavailableView("Hesabında bu bölümde içerik yok", systemImage: "tray")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(model.failureMessages(of: kind), id: \.self) { message in
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }
                    if kind == .live { liveLists } else { filmLists }
                }
                .padding(.vertical)
            }
            .navigationDestination(for: LiveGroup.self) { group in
                let sections = arranged(catalog.liveSections.first { $0.group == group }?.sections ?? [])
                Group {
                    if group == .radio {
                        List { CategoryLinks(sections: sections) }
                    } else {
                        LiveGroupPage(sections: sections)
                    }
                }
                .playsChannelsHere(title: group.rawValue, first: group == .radio ? nil : sections.first?.items.first)
            }
            .navigationDestination(for: Genre.self) { genre in
                CategoryView(
                    title: genre.rawValue, items: catalog.genres.first { $0.genre == genre }?.items ?? [])
            }
            .navigationDestination(for: Newest.self) { _ in
                CategoryView(title: kind == .live ? "Yeni eklenen kanallar" : kind == .movie ? "Yeni eklenen filmler" : "Yeni eklenen diziler", items: catalog.newest)
            }
            .navigationDestination(for: LiveList.self) { list in
                switch list {
                case .recents:
                    CategoryView(title: "Son izlenen kanallar", items: model.recents)
                        .toolbar { if !model.recents.isEmpty { ClearRecentsButton() } }
                case .favorites: CategoryView(title: "Favori kanallar", items: model.favorites.filter { $0.kind == .live })
                }
            }
            .navigationDestination(for: MediaCategory.self) { category in
                Group {
                    if catalog.liveSections.first(where: { $0.group == .radio })?.sections.contains(where: { $0.id == category.id }) == true {
                        AccountRadioView(category: AccountRadio(id: category.id))
                    } else {
                        CategoryView(title: category.name, items: catalog.section(id: category.id)?.items ?? [], showsNewest: true)
                    }
                }
                    .onAppear { if kind == .live { lastCategory = category.id } }
            }
        }
    }

    @ViewBuilder
    private var liveLists: some View {
        ChannelMix()
        recentShelf
        OnAirFilms(allowsPreview: false)
        favoriteShelf
        newestChannels
        RowGroup(title: "Kategoriler") {
            ForEach(catalog.liveSections.arranged(by: model.order(of: .groups, in: kind), id: \.group.rawValue)) { group in
                let count = group.sections.reduce(0) { $0 + $1.items.count }
                if group.sections.count == 1 {
                    // Altında tek kategori varsa araya boş bir adım konmaz.
                    GroupRow(title: group.group.rawValue, count: count, value: group.sections[0].category)
                } else {
                    GroupRow(title: group.group.rawValue, count: count, value: group.group)
                }
            }
        }
    }

    @ViewBuilder
    private var recentShelf: some View {
        if !model.recents.isEmpty {
            Shelf(title: "Son izlenen kanallar") {
                HStack(spacing: 12) {
                    ClearRecentsButton()
                    NavigationLink("Tümü", value: LiveList.recents)
                }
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
    private var filmLists: some View {
        TitleMix(title: kind == .movie ? "Filmlerde ne var?" : "Dizilerde ne var?", items: catalog.newest, section: kind == .movie ? .movie : .series) { EmptyView() }
        newestTitles
        favoriteShelf
        if !catalog.genres.isEmpty {
            RowGroup(title: "Türler") {
                ForEach(catalog.genres.arranged(by: model.order(of: .groups, in: kind), id: \.genre.rawValue)) { group in
                    GroupRow(title: group.genre.rawValue, count: group.items.count, value: group.genre)
                }
            }
        }
        RowGroup(title: "Kategoriler") {
            ForEach(sections) { section in
                GroupRow(title: section.category.name, count: section.items.count, value: section.category)
            }
        }
    }

    /// Kendiliğinden değişmeyen sıra, kartların hemen altında.
    @ViewBuilder
    private var newestTitles: some View {
        if !catalog.newest.isEmpty {
            Shelf(title: kind == .movie ? "Yeni eklenen filmler" : "Yeni eklenen diziler") {
                NavigationLink("Tümü", value: Newest())
            } content: {
                ForEach(catalog.newest.prefix(20)) { PosterCell(item: $0).posterWidth() }
            }
        }
    }

    @ViewBuilder
    private var newestChannels: some View {
        if !catalog.newest.isEmpty {
            Shelf(title: "Yeni eklenen kanallar") {
                NavigationLink("Tümü", value: Newest())
            } content: {
                ForEach(catalog.newest.prefix(12)) { ChannelCard(item: $0) }
            }
        }
    }

    @ViewBuilder
    private var favoriteShelf: some View {
        let favorites = model.favorites.filter { $0.kind == kind }
        if !favorites.isEmpty {
            Shelf(title: "Favorilerin") {
                ForEach(favorites) { item in
                    if kind == .live {
                        ChannelCard(item: item)
                    } else {
                        PosterCell(item: item).posterWidth()
                    }
                }
            }
        }
    }
}

/// Hesap gerektirmeyen televizyon kanalları. Yalnızca hesap eklenmemişken görünür, hepsi Keşfet'te de var.
private struct FreeTelevision: View {
    var body: some View {
        RowGroup(title: "Ücretsiz kanallar") {
            OpenChannelRows()
        }
    }
}

private struct CategoryLinks: View {
    let sections: [Catalog.Section]

    var body: some View {
        ForEach(sections) { section in
            NavigationLink(value: section.category) {
                CountRow(title: section.category.name, count: section.items.count)
            }
        }
    }
}

struct CountRow: View {
    let title: String
    let count: Int

    var body: some View {
        LabeledContent(title, value: count, format: .number)
    }
}

/// Dokunulan kanal yeni sayfaya geçmeden listenin üstünde açılır, liste altında kalır.
private struct ChannelsHere: ViewModifier {
    let title: String
    /// Sayfaya girince kendiliğinden açılacak kanal.
    let first: MediaItem?
    let root: Root?
    @State private var screen = ScreenShape.shared
    @State private var playing: MediaItem?

    /// Sekmenin ilk sayfası. Başka sekmeye ya da sayfaya geçince yayın kapanır, dönünce yeniden açılır.
    struct Root {
        let isActive: Bool
        let showsPlayer: Binding<Bool>
    }

    init(title: String, first: MediaItem?, root: Root? = nil) {
        self.title = title
        self.first = first
        self.root = root
        // Görüntünün yeri sayfayla birlikte gelir, sonradan listeyi aşağı itmez.
        _playing = State(initialValue: first)
    }

    func body(content: Content) -> some View {
        let shown = root?.isActive == false ? nil : playing
        let coversList = shown != nil && screen.isLandscape
        VStack(spacing: 0) {
            if let shown {
                LivePlayerView(item: shown, follows: $playing, isRoot: root != nil)
                    .transition(root == nil ? .move(edge: .top).combined(with: .opacity) : .identity)
            }
            // Yatayda görüntü bütün ekranı kaplar. Liste kaldırılmaz, dönünce yeri değişmez.
            content
                .environment(\.opensChannelHere, { item in withAnimation(.snappy) { playing = item } })
                .environment(\.channelHere, shown?.id)
                // Üstte kanal açıkken kartların ön izlemesi hesabın ikinci bağlantısını almaz.
                .transformEnvironment(\.isTabVisible) { if root != nil, shown != nil { $0 = false } }
                .frame(maxHeight: coversList ? 0 : .infinity)
                .opacity(coversList ? 0 : 1)
                .accessibilityHidden(coversList)
        }
        .ignoresSafeArea(edges: coversList ? .all : [])
        .measuresScreen()
        .navigationTitle(root == nil ? shown?.name ?? title : title)
        .navigationBarTitleDisplayMode(.inline)
        // Liste sonradan gelirse ya da ayar açılırsa.
        .onChange(of: first?.id) { if root != nil, playing == nil { playing = first } }
        .onChange(of: shown != nil, initial: true) { _, isShown in root?.showsPlayer.wrappedValue = isShown }
    }
}

extension View {
    func playsChannelsHere(title: String, first: MediaItem? = nil) -> some View {
        modifier(ChannelsHere(title: title, first: first))
    }
}

/// Bir grubun (Spor, Haber) kategorileri. Dokununca kanallar aynı sayfada, satırın altında açılır.
private struct LiveGroupPage: View {
    let sections: [Catalog.Section]
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""
    @State private var opened: String?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                NewestRow(channels: sections.flatMap(\.items))
                ForEach(sections) { section in
                    category(section, proxy)
                    if opened == section.id {
                        ForEach(section.items) { MediaRow(item: $0) }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    private func category(_ section: Catalog.Section, _ proxy: ScrollViewProxy) -> some View {
        let isOpen = opened == section.id
        return Button {
            withAnimation(.snappy) { opened = isOpen ? nil : section.id }
            guard !isOpen else { return }
            lastCategory = section.id
            Task {
                // Üstteki açık kategori kapanınca basılan satır ekranın dışına kaymasın.
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.snappy) { proxy.scrollTo(section.id, anchor: .top) }
            }
        } label: {
            HStack(spacing: 10) {
                Text(section.category.name)
                    .fontWeight(isOpen ? .semibold : .regular)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(section.items.count, format: .number).foregroundStyle(.secondary)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(section.id)
        .accessibilityValue(isOpen ? "Açık" : "Kapalı")
    }
}

/// Kategorinin kendi yeni kanalları, listenin başında.
private struct NewestRow: View {
    let channels: [MediaItem]

    var body: some View {
        let items = newest
        // Kategorideki kanalların hepsi yeniyse aynı liste iki kez görünmez.
        if !items.isEmpty, items.count < channels.count {
            Section {
                Shelf(title: "Yeni eklenenler") {
                    EmptyView()
                } content: {
                    ForEach(items) { ChannelCard(item: $0) }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
    }

    /// Son bir ayda eklenenler.
    private var newest: [MediaItem] {
        let start = Int(Date.now.timeIntervalSince1970) - 30 * 24 * 3600
        var seen = Set<String>()
        return channels.filter { ($0.addedAt ?? 0) > start && seen.insert($0.id).inserted }
            .sorted { ($0.addedAt ?? 0) > ($1.addedAt ?? 0) }.prefix(12).map { $0 }
    }
}

struct CategoryView: View {
    let title: String
    let items: [MediaItem]
    var showsNewest = false

    var body: some View {
        if items.first?.kind == .live {
            page.playsChannelsHere(title: title, first: items.first)
        } else {
            page.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        }
    }

    private var page: some View {
        Group {
            if items.first?.kind == .live {
                List {
                    if showsNewest { NewestRow(channels: items) }
                    Section {
                        ForEach(items) { MediaRow(item: $0) }
                    } footer: {
                        if ActorPhotos.isActorCategory(title) { Text("Oyuncu fotoğrafları: Vikipedi, Wikimedia Commons") }
                    }
                }
                .listStyle(.insetGrouped)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
                        ForEach(items) { PosterCell(item: $0) }
                    }
                    .padding()
                }
            }
        }
        .task {
            if items.first?.kind == .live, ActorPhotos.isActorCategory(title) {
                await ActorPortraits.shared.load(items.map(\.name))
            }
        }
    }
}

/// Son izlenen kanalların hepsini, sorduktan sonra siler.
private struct ClearRecentsButton: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false

    var body: some View {
        Button("Temizle") { asks = true }
            .accessibilityHint("Son izlenen kanalların hepsini siler")
            .confirmationDialog("Son izlenen kanalların hepsi silinsin mi?", isPresented: $asks, titleVisibility: .visible) {
                Button("Tümünü sil", role: .destructive) { withAnimation { model.removeAllRecents() } }
            } message: {
                Text("Favorilerin ve kaldığın yerler kalır.")
            }
    }
}
