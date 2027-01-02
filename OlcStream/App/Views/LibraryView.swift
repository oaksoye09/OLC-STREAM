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
    @State private var showsAddSource = false
    @State private var showsArrange = false
    /// Canlı'nın ilk sayfasında, listenin üstünde kanal açık mı.
    @State private var showsPlayer = false
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(Interface.storageKey) private var interface = Interface.modern
    @AppStorage(ScreenDesign.storageKey) private var screenDesign = ScreenDesign.standard
    @State private var showsSearch = false

    /// Canlı'da kanal açıkken geçerli olan tasarım.
    private var liveDesign: ScreenDesign { kind == .live && interface == .modern && showsPlayer ? screenDesign : .standard }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .weatherOnTop(above: kind.title, hidesTitle: showsPlayer && liveDesign != .mosaic, hidesWhenFull: showsPlayer)
                .modifier(DesignedHeader())
                .mediaDestinations()
                .navigationDestination(for: MultiScreen.self) { _ in MultiScreenView() }
                // Düğmeler listelerin yanında durur, üstte boş bir çubuk kalmasın.
                .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showsAddSource) { AddSourceView() }
        .task { await model.loadIfNeeded(kind) }
    }

    @ViewBuilder
    private var content: some View {
        if model.supports(kind) {
            loadedContent
        } else if !model.sources.isEmpty {
            ContentUnavailableView(
                tr("Bu bölüm için Xtream hesabı gerekli"), systemImage: kind.symbol,
                description: Text(tr("Eklediğin M3U listesindeki her şey Canlı sekmesinde.")))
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
            Label(tr("Hesabını ekle"), systemImage: "person.badge.plus")
        } description: {
            Text(tr("Diğer yayınlar kendi Xtream hesabından, M3U listenden veya eklentinden gelir."))
        } actions: {
            Button(tr("Hesap ekle")) { showsAddSource = true }
                .mainButton()
        }
    }

    @ViewBuilder
    private var loadedContent: some View {
        switch model.state(of: kind) {
        case .idle, .loading:
            ProgressView(tr("Yükleniyor"))
        case .failed(let message):
            ContentUnavailableView {
                Label(tr("Yüklenemedi"), systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button(tr("Yeniden dene")) { Task { await model.load(kind) } }
                    .mainButton()
            }
        case .loaded(let catalog):
            designedPage(catalog)
                .topSearch(text: $query, prompt: tr("\(kind.title) ara"), hidesWhenFull: showsPlayer, isOpened: searchState)
                .sheet(isPresented: $showsArrange) { ArrangeView(kind: kind, catalog: catalog, model: model) }
        }
    }

    /// Tasarımlarda görüntü en üstte durur, arama kategorilerin yanındaki düğmeyle açılır.
    private var searchState: Binding<Bool>? { liveDesign == .standard ? nil : $showsSearch }

    private var searchOpener: (@MainActor @Sendable () -> Void)? {
        guard liveDesign != .standard else { return nil }
        let isOpened = $showsSearch
        return { isOpened.wrappedValue = true }
    }

    private func designedPage(_ catalog: Catalog) -> some View {
        catalogPage(catalog)
            .onAppear { openLive(catalog) }
            .environment(\.opensSearch, searchOpener)
            .safeAreaInset(edge: .top, spacing: 0) { magazineTitle }
    }

    @ViewBuilder
    private var magazineTitle: some View {
        if liveDesign == .magazine {
            UnlessFull(hides: true) { MagazineTitle() }
        }
    }

    /// Canlı'ya geçince kanal beklemeden listenin üstünde açılır.
    @ViewBuilder
    private func catalogPage(_ catalog: Catalog) -> some View {
        let list = CatalogList(
            kind: kind, catalog: catalog, query: query, start: kind == .live ? firstChannel(catalog) : nil,
            arrange: { showsArrange = true }, openMultiScreen: { path.append(MultiScreen()) })
        // Klasik'te ilk sayfada yalnızca klasörler vardır, kanal klasörün içinde açılır.
        if kind == .live, interface == .modern, !catalog.isEmpty {
            list.modifier(
                ChannelsHere(
                    title: kind.title, first: startsByItself ? firstChannel(catalog) : nil,
                    root: .init(isFirstPage: path.isEmpty, showsPlayer: $showsPlayer)))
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
        let groups = catalog.liveSections.arranged(by: model.order(of: .groups, in: .live), id: \.id)
        let channels = groups.first { $0.group != .radio }?.channels ?? []
        // Az önce yalnızca uyarı ya da "yayın yok" yazısı gösteren kanalla başlanmaz.
        return channels.prefix(20).first { !OffAirScreen.isKnown($0.id) } ?? channels.first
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
            if interface == .classic, catalog.liveSections.contains(where: { $0.id == lastCategory }) {
                path.append(Folder.group(lastCategory))
                return
            }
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
            guard let last = model.recents.first(where: { catalog.section(containing: $0) != nil }),
                let section = catalog.section(containing: last)
            else { return }
            path.append(section.category)
            channels = section.items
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

/// Üstteki başlık ve arama da seçilen tasarımın rengindedir, koyu zeminde siyah yazı kalmaz.
private struct DesignedHeader: ViewModifier {
    @AppStorage(ScreenDesign.storageKey) private var chosen = ScreenDesign.standard
    @AppStorage(Interface.storageKey) private var interface = Interface.modern
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let design = interface == .classic ? .standard : chosen
        content
            .background { if design != .standard { design.backdrop.ignoresSafeArea() } }
            .environment(\.colorScheme, design.scheme ?? scheme)
    }
}

private enum LiveList: Hashable {
    case favorites
}

private struct CatalogList: View {
    @Environment(AppModel.self) private var model
    let kind: MediaKind
    let catalog: Catalog
    let query: String
    /// Canlı'da üstte açılacak kanal.
    let start: MediaItem?
    let arrange: () -> Void
    let openMultiScreen: () -> Void
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""

    private var sections: [Catalog.Section] {
        arranged(catalog.sections)
    }

    private func arranged(_ sections: [Catalog.Section]) -> [Catalog.Section] {
        sections.arranged(by: model.order(of: .categories, in: kind), id: \.category.id)
    }

    /// Kullanıcının verdiği adla aranan kanallar.
    private var renamed: [MediaItem] {
        guard kind == .live else { return [] }
        let words = query.searchKey.split(separator: " ")
        let names = Names.shared.channels.filter { entry in words.allSatisfy { entry.value.searchKey.contains($0) } }
        guard !names.isEmpty else { return [] }
        var seen = Set<String>()
        return catalog.sections.flatMap(\.items).filter { names[$0.name] != nil && seen.insert($0.id).inserted }
    }

    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        if isSearching {
            let results = catalog.oncePerTitle(renamed + catalog.search(query))
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                Group {
                    if kind == .live {
                        List { ChannelCards(channels: results) }.cardList()
                    } else {
                        List(results) { MediaRow(item: $0) }.listStyle(.insetGrouped)
                    }
                }
                .refreshable { await model.load(kind) }
            }
        } else if catalog.isEmpty {
            ContentUnavailableView(tr("Hesabında bu bölümde içerik yok"), systemImage: "tray")
        } else {
            lists
            .navigationDestination(for: Genre.self) { genre in
                CategoryView(
                    title: genre.shownValue, items: catalog.genres.first { $0.genre == genre }?.items ?? [])
            }
            .navigationDestination(for: SmartList.self) { SmartListPage(id: $0.id) }
            .navigationDestination(for: FilmSeriesList.self) { FilmSeriesPage(list: $0) }
            .navigationDestination(for: FilmSeries.self) { CategoryView(title: $0.title, items: $0.films) }
            .navigationDestination(for: LiveList.self) { list in
                switch list {
                case .favorites: CategoryView(title: tr("Favori kanallar"), items: model.favorites.filter { $0.kind == .live })
                }
            }
            .navigationDestination(for: MediaCategory.self) { category in
                Group {
                    if catalog.liveSections.first(where: { $0.group == .radio })?.sections.contains(where: { $0.id == category.id }) == true {
                        AccountRadioView(category: AccountRadio(id: category.id))
                    } else {
                        CategoryView(title: category.shownName, items: catalog.section(id: category.id)?.items ?? [])
                    }
                }
                    .onAppear { if kind == .live { lastCategory = category.id } }
            }
        }
    }

    @ViewBuilder
    private var lists: some View {
        if interface == .classic {
            VStack(spacing: 0) {
                failures
                ClassicFolders(
                    kind: kind, catalog: catalog, groups: kind == .live ? liveGroups : [], genres: showsGenres ? shownGenres : [],
                    sections: sections, arrange: arrange, openMultiScreen: openMultiScreen)
            }
        } else if kind == .live {
            VStack(spacing: 0) {
                failures
                LiveCategories(groups: liveGroups, start: start, arrange: arrange, openMultiScreen: openMultiScreen)
            }
        } else if design != .standard {
            VStack(spacing: 0) {
                failures
                FilmDesigned(
                    design: design, kind: kind, catalog: catalog, sections: sections, genres: showsGenres ? shownGenres : [],
                    arrange: arrange)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    failures
                    filmLists
                }
                .padding(.vertical)
            }
            .refreshable { await model.load(kind) }
        }
    }

    private var failures: some View {
        ForEach(model.failureMessages(of: kind), id: \.self) { message in
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
        }
    }

    /// Ana kategoriler, kullanıcının verdiği sırayla.
    private var liveGroups: [Catalog.LiveSection] {
        catalog.liveSections.arranged(by: model.order(of: .groups, in: kind), id: \.id)
    }

    @AppStorage(LiveSettings.genres) private var showsGenres = true
    @AppStorage(Interface.storageKey) private var interface = Interface.modern
    @AppStorage(ScreenDesign.storageKey) private var design = ScreenDesign.standard

    private var shownGenres: [Catalog.GenreGroup] {
        catalog.genres.arranged(by: model.order(of: .groups, in: kind), id: \.genre.rawValue)
    }

    @ViewBuilder
    private var filmLists: some View {
        TitleMix(title: kind == .movie ? tr("Filmlerde ne var?") : tr("Dizilerde ne var?"), items: catalog.newest, section: kind == .movie ? .movie : .series) { EmptyView() }
        favoriteShelf
        FilmSeriesShelf(kind: kind)
        SmartListRows(kind: kind)
        if showsGenres, !catalog.genres.isEmpty {
            RowGroup(title: tr("Türler")) {
                ForEach(shownGenres) { group in
                    GroupRow(title: group.genre.shownValue, count: group.items.count, value: group.genre)
                }
            }
        }
        RowGroup(title: tr("Kategoriler")) {
            HStack(spacing: 8) {
                CategoryLockButton()
                Button(tr("Sırala"), systemImage: "arrow.up.arrow.down", action: arrange)
            }
        } content: {
            ForEach(sections) { section in
                GroupRow(title: section.category.shownName, count: section.items.count, value: section.category)
            }
        }
    }

    @ViewBuilder
    private var favoriteShelf: some View {
        let favorites = model.favorites.filter { $0.kind == kind }
        if !favorites.isEmpty {
            Shelf(title: tr("Favorilerin")) {
                ForEach(favorites) { item in
                    PosterCell(item: item).posterWidth()
                }
            }
        }
    }
}

/// Hesap gerektirmeyen televizyon kanalları. Yalnızca hesap eklenmemişken görünür, hepsi Keşfet'te de var.
private struct FreeTelevision: View {
    var body: some View {
        RowGroup(title: tr("Ücretsiz kanallar")) {
            OpenChannelRows()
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
    /// Burada okunur: sekme değişince liste yeniden kurulmaz.
    @Environment(\.isTabVisible) private var isTabVisible
    @State private var playing: MediaItem?
    @AppStorage(ScreenDesign.storageKey) private var design = ScreenDesign.standard
    /// Radyo açılınca kapandı. Radyo durunca kanal kendiliğinden geri gelmez, sekmeye dönünce gelir.
    @State private var isClosedForRadio = false

    /// Sekmenin ilk sayfası. Başka sekmeye ya da sayfaya geçince yayın kapanır, dönünce yeniden açılır.
    struct Root {
        let isFirstPage: Bool
        let showsPlayer: Binding<Bool>
    }

    init(title: String, first: MediaItem?, root: Root? = nil) {
        self.title = title
        self.first = first
        self.root = root
        // Görüntünün yeri sayfayla birlikte gelir, sonradan listeyi aşağı itmez.
        _playing = State(initialValue: first)
    }

    /// Sekmenin ilk sayfası değilse boştur.
    private var isActive: Bool? { root.map { $0.isFirstPage && isTabVisible } }

    func body(content: Content) -> some View {
        let shown = isActive == false ? nil : playing
        PlayerOverList(hasPlayer: shown != nil) {
            if let shown {
                LivePlayerView(item: shown, follows: $playing, isRoot: root != nil, design: root == nil ? .standard : design)
                    .transition(root == nil ? .move(edge: .top).combined(with: .opacity) : .identity)
            }
        } list: {
            content
                .environment(\.opensChannelHere, { item in
                    // Görüntü zaten açıksa yalnızca kanal değişir, canlandırma listenin satırlarını oynatır.
                    if playing == nil { withAnimation(.snappy) { playing = item } } else { playing = item }
                })
                .environment(\.closesChannelHere, {
                    isClosedForRadio = true
                    playing = nil
                })
                .environment(\.channelHere, shown?.id)
                .environment(\.playingHere, shown)
                // Üstte kanal açıkken kartların ön izlemesi hesabın ikinci bağlantısını almaz.
                .transformEnvironment(\.isTabVisible) { if root != nil, shown != nil { $0 = false } }
        }
        .measuresScreen()
        .navigationTitle(root == nil ? shown?.shownName ?? title : title)
        .navigationBarTitleDisplayMode(.inline)
        // Liste sonradan gelirse ya da ayar açılırsa.
        .onChange(of: first?.id) { if root != nil, playing == nil, !isClosedForRadio { playing = first } }
        .onChange(of: isActive) { _, isActive in
            guard isActive == true, isClosedForRadio else { return }
            isClosedForRadio = false
            if playing == nil { playing = first }
        }
        .onChange(of: shown != nil, initial: true) { _, isShown in root?.showsPlayer.wrappedValue = isShown }
    }
}

/// Kanal ile altındaki liste. Tam ekranda görüntü bütün ekranı kaplar, liste kaldırılmaz.
/// Tam ekrana yalnızca burada bakılır: liste yeniden kurulmaz, geçiş basıldığı an olur.
private struct PlayerOverList<Player: View, Items: View>: View {
    let hasPlayer: Bool
    @ViewBuilder let player: Player
    @ViewBuilder let list: Items

    var body: some View {
        let coversList = hasPlayer && ScreenShape.shared.isFull
        PlayerOverListLayout(coversList: coversList) {
            player
            list
                .opacity(coversList ? 0 : 1)
                .allowsHitTesting(!coversList)
                .accessibilityHidden(coversList)
                .layoutValue(key: IsList.self, value: true)
        }
        .ignoresSafeArea(edges: coversList ? .all : [])
    }
}

private struct IsList: LayoutValueKey {
    static let defaultValue = false
}

/// Üstte görüntü, kalan yerde liste. Görüntü bütün ekranı kaplarken liste son boyunda bekler:
/// boyu sıfıra inip geri gelseydi bütün satırları her geçişte baştan kurulurdu.
private struct PlayerOverListLayout: Layout {
    let coversList: Bool

    struct Cache { var list: CGRect? }

    func makeCache(subviews: Subviews) -> Cache { Cache() }
    func updateCache(_ cache: inout Cache, subviews: Subviews) {}

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 480))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        var top: CGFloat = 0
        for player in subviews where !player[IsList.self] {
            if coversList {
                player.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            } else {
                let height = player.sizeThatFits(ProposedViewSize(bounds.size)).height
                player.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: height))
                top += height
            }
        }
        for list in subviews where list[IsList.self] {
            var place = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
            if coversList { place = cache.list ?? CGRect(origin: .zero, size: bounds.size) } else { cache.list = place }
            list.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }
}

extension View {
    func playsChannelsHere(title: String, first: MediaItem? = nil) -> some View {
        modifier(ChannelsHere(title: title, first: first))
    }
}

struct CategoryView: View {
    let title: String
    let items: [MediaItem]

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
                    Section {
                        ChannelCards(channels: items)
                    } footer: {
                        if ActorPhotos.isActorCategory(title) { Text(tr("Oyuncu fotoğrafları: Vikipedi, Wikimedia Commons")) }
                    }
                }
                .cardList()
            } else if items.isEmpty {
                ContentUnavailableView(tr("Burada henüz bir şey yok"), systemImage: "tray")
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
