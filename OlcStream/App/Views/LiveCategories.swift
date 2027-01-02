import StreamCore
import SwiftUI

/// Canlı'nın ilk sayfası: kategoriler üstte yana kayar, seçilenin kanalları altında listelenir.
struct LiveCategories: View {
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @Environment(\.opensChannelHere) private var opensHere
    @Environment(\.channelHere) private var channelHere
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""
    @AppStorage(LiveSettings.opening) private var opening = LiveOpening.home
    @AppStorage(LiveSettings.startsChannel) private var startsChannel = true
    let groups: [Catalog.LiveSection]
    /// Sayfa açılırken bu kanalın kategorisi seçili gelir.
    let start: MediaItem?
    let arrange: () -> Void
    let openMultiScreen: () -> Void
    @AppStorage(ScreenDesign.storageKey) private var design = ScreenDesign.standard
    @State private var chosen: String?

    private static var featuredID: String { "one-cikanlar" }
    private static var favoritesID: String { "favoriler" }

    private var favorites: [MediaItem] { model.favorites.filter { $0.kind == .live } }

    private var chips: [Chip] {
        var chips = [Chip(id: Self.featuredID, title: tr("Oynayan filmler"), symbol: "film")]
        if !favorites.isEmpty { chips.append(Chip(id: Self.favoritesID, title: tr("Favoriler"), symbol: "star.fill")) }
        return chips + groups.map { group in
            Chip(id: group.id, title: group.shownTitle, count: group.channels.count)
        }
    }

    private var startGroup: String {
        let playing = start.flatMap { start in
            groups.first { $0.group != .radio && $0.channels.contains { $0.id == start.id } }
                ?? groups.first { $0.group != .radio && $0.sections.contains { $0.items.contains { $0.id == start.id } } }
        }
        let first = groups.first { $0.group != .radio }
        return (playing ?? first)?.id ?? Self.featuredID
    }

    var body: some View {
        let chips = self.chips
        // Hesap gizlenince ya da favoriler boşalınca seçili kategori kalkmış olabilir.
        let selected = chips.contains { $0.id == chosen } ? chosen ?? startGroup : startGroup
        let group = groups.first { $0.id == selected }
        VStack(spacing: 0) {
            DesignedNow(design: design)
            // Radyolar ve oynayan filmler her tasarımda kendi listesiyle görünür.
            if design != .standard, let channels = designed(selected, group) {
                ScreenDesigned(
                    design: design, chips: chips, selected: selected, items: channels, choose: { choose($0) }, arrange: arrange,
                    openMultiScreen: openMultiScreen, refresh: { await model.load(.live) })
            } else {
                VStack(spacing: 0) {
                    ChipStrip(chips: chips, selected: selected, choose: { choose($0) }, arrange: arrange, openMultiScreen: openMultiScreen)
                    // Yenileme yalnızca listeye verilir, yoksa kategori sırası da aşağı çekilip yenileniyor.
                    let list = page(selected, group).refreshable { await model.load(.live) }
                    list
                }
            }
        }
        .onAppear {
            guard chosen == nil else { return }
            let returns = opening == .lastCategory && groups.contains { $0.id == lastCategory }
            chosen = returns ? lastCategory : startGroup
        }
    }

    private func designed(_ selected: String, _ group: Catalog.LiveSection?) -> [MediaItem]? {
        if selected == Self.favoritesID { return favorites }
        guard let group, group.group != .radio else { return nil }
        return FilmChannelOrder.shared.arranged(group)
    }

    @ViewBuilder
    private func page(_ selected: String, _ group: Catalog.LiveSection?) -> some View {
        if let group, group.group == .radio {
            // Bütün hesapların radyoları da kanallar gibi tek listede, alfabetik.
            AccountRadioList(items: group.channels, title: group.title)
        } else if let group {
            // Bütün hesapların o türdeki kanalları tek listede. Başka kategoriye geçince liste baştan başlar.
            GroupChannels(group: group).id(selected)
        } else if selected == Self.favoritesID {
            List { ChannelCards(channels: favorites) }.cardList()
        } else {
            OnAirFilms()
        }
    }

    private func choose(_ id: String) {
        guard id != chosen else { return }
        chosen = id
        if id == Self.favoritesID {
            play(favorites)
        } else if let group = groups.first(where: { $0.id == id }), group.group != .radio {
            lastCategory = id
            FilmChannelOrder.shared.renew(group)
            play(FilmChannelOrder.shared.arranged(group))
        }
    }

    /// Kategorinin ilk kanalı üstte açılır. İzlenen kanal zaten o kategorideyse ya da radyo çalıyorsa bölünmez.
    private func play(_ channels: [MediaItem]) {
        guard startsChannel, !radio.isOn, !FloatingTour.shared.isOn, let first = channels.prefix(20).first(where: { !OffAirScreen.isKnown($0.id) }) ?? channels.first,
            !channels.contains(where: { $0.id == channelHere })
        else { return }
        opensHere?(first)
    }
}

struct GroupChannels: View {
    let group: Catalog.LiveSection
    @State private var order = FilmChannelOrder.shared
    @State private var arranges = false

    var body: some View {
        List {
            orderButtons
            Section {
                ChannelCards(channels: order.arranged(group))
            } footer: {
                if hasActors { Text(tr("Oyuncu fotoğrafları: Vikipedi, Wikimedia Commons")) }
            }
        }
        .cardList()
        .task {
            for section in group.sections where ActorPhotos.isActorCategory(section.category.name) {
                await ActorPortraits.shared.load(section.items.map(\.name))
            }
        }
    }

    private var orderButtons: some View {
        let mode = order.mode(of: group)
        return HStack(spacing: 8) {
            // Seçiliyken yeniden dokununca dizme sayfası açılır.
            Button(tr("Kendi sıram"), systemImage: "hand.draw") {
                if mode == .own || order.chosen(in: group.channels).isEmpty { arranges = true }
                order.use(.own, in: group)
            }
            .glassButton(isLit: mode == .own)
            Button(tr("İPTV sırası")) { order.use(.accounts, in: group) }.glassButton(isLit: mode == .accounts)
            Button(tr("Karışık"), systemImage: "shuffle") { order.use(.mixed, in: group) }.glassButton(isLit: mode == .mixed)
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .sheet(isPresented: $arranges) { FilmChannelArranger(channels: group.channels) }
    }

    private var hasActors: Bool { group.sections.contains { ActorPhotos.isActorCategory($0.category.name) } }
}

/// Bir kategorinin kanallarından başa gelecekleri seçme ve sürükleyerek sıralama.
private struct FilmChannelArranger: View {
    @Environment(\.dismiss) private var dismiss
    let channels: [MediaItem]
    @State private var order = FilmChannelOrder.shared
    @State private var query = ""
    @State private var isCopied = false

    var body: some View {
        let chosen = order.chosen(in: channels)
        NavigationStack {
            List {
                if query.isEmpty {
                    Section {
                        ForEach(chosen) { row($0) }
                            .onMove { from, to in
                                var ids = chosen.map(\.id)
                                ids.move(fromOffsets: from, toOffset: to)
                                order.arrange(ids)
                            }
                            .onDelete { offsets in
                                let removed = Set(offsets.map { chosen[$0].id })
                                order.first.removeAll(where: removed.contains)
                            }
                    } header: {
                        Text(tr("En üstte"))
                    } footer: {
                        Text(chosen.isEmpty ? tr("Aşağıdan artıya bastığın kanallar buraya gelir.") : tr("Sağdaki çizgilerden tutup sürükle."))
                    }
                }
                Section(tr("Bütün kanallar")) {
                    ForEach(others) { channel in
                        Button { order.first.append(channel.id) } label: {
                            HStack {
                                row(channel)
                                Spacer()
                                Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("\(channel.shownName), başa al"))
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Kanal ara"))
            .navigationTitle(tr("Kendi sıram"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Bitti")) { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Button(isCopied ? tr("Kopyalandı") : tr("Listeyi kopyala")) {
                        UIPasteboard.general.string = chosen.enumerated().map { "\($0.offset + 1). \($0.element.name)" }.joined(separator: "\n")
                        isCopied = true
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .onChange(of: order.first) { isCopied = false }
        }
    }

    private var others: [MediaItem] {
        let ids = Set(order.first)
        let key = query.searchKey
        return channels.filter { !ids.contains($0.id) && (key.isEmpty || $0.name.searchKey.contains(key)) }
    }

    private func row(_ channel: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(channel.shownName)
            SourceLabel(item: channel)
        }
    }
}

struct Chip: Identifiable {
    let id: String
    let title: String
    var symbol: String?
    var count: Int?
}

/// Yana kayan seçim düğmeleri. Sağında hepsini alt alta gösteren menü ve sıralama durur.
struct ChipStrip: View {
    let chips: [Chip]
    let selected: String
    let choose: (String) -> Void
    let arrange: () -> Void
    /// Yalnızca Canlı'da vardır.
    let openMultiScreen: (() -> Void)?
    @Environment(\.opensSearch) private var opensSearch
    @State private var showsAll = false

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(chips) { chip in
                            Button { choose(chip.id) } label: { label(chip) }
                                .glassButton(isLit: chip.id == selected)
                                .accessibilityAddTraits(chip.id == selected ? .isSelected : [])
                                .id(chip.id)
                        }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)
                // Hepsi sığıyorsa sıra yerinden oynamaz.
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onAppear { proxy.scrollTo(selected, anchor: .center) }
                .onChange(of: selected) { withAnimation(.snappy) { proxy.scrollTo(selected, anchor: .center) } }
            }
            HStack(spacing: 8) {
                if let opensSearch {
                    Button(action: opensSearch) { Image(systemName: "magnifyingglass").frame(width: 20, height: 20) }
                        .accessibilityLabel(tr("Ara"))
                }
                Button { showsAll = true } label: {
                    Image(systemName: "list.bullet").frame(width: 20, height: 20)
                }
                .accessibilityLabel(tr("Bütün kategoriler"))
                Button(action: arrange) {
                    Image(systemName: "arrow.up.arrow.down").frame(width: 20, height: 20)
                }
                .accessibilityLabel(tr("Sırala"))
                CategoryLockButton().labelStyle(.iconOnly)
            }
            .glassButton()
            .buttonBorderShape(.circle)
            .padding(.horizontal, 8)
        }
        .font(.subheadline.weight(.medium))
        .frame(height: 48)
        .sheet(isPresented: $showsAll) {
            CategorySheet(chips: chips, selected: selected, choose: choose, openMultiScreen: openMultiScreen)
        }
    }

    private func label(_ chip: Chip) -> some View {
        HStack(spacing: 6) {
            if let symbol = chip.symbol { Image(systemName: symbol).font(.caption) }
            Text(chip.title).lineLimit(1)
            if let count = chip.count { Text(count, format: .number).font(.caption2).opacity(0.65) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Bütün kategoriler alt alta, kanal sayılarıyla ve aramayla.
private struct CategorySheet: View {
    @Environment(\.dismiss) private var dismiss
    let chips: [Chip]
    let selected: String
    let choose: (String) -> Void
    /// Yalnızca Canlı'da vardır.
    let openMultiScreen: (() -> Void)?
    @State private var query = ""

    private var found: [Chip] {
        let key = query.searchKey
        return key.isEmpty ? chips : chips.filter { $0.title.searchKey.contains(key) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(found) { row($0) } }
                if query.isEmpty, let openMultiScreen {
                    Button(tr("Çoklu ekran"), systemImage: "rectangle.split.2x2") {
                        dismiss()
                        openMultiScreen()
                    }
                }
            }
            .overlay { if found.isEmpty { ContentUnavailableView.search(text: query) } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Kategori ara"))
            .navigationTitle(tr("Kategoriler"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Bitti")) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ chip: Chip) -> some View {
        Button {
            choose(chip.id)
            dismiss()
        } label: {
            HStack {
                if let symbol = chip.symbol { Image(systemName: symbol).foregroundStyle(.tint) }
                Text(chip.title).foregroundStyle(Color.primary)
                Spacer()
                if let count = chip.count { Text(count, format: .number).foregroundStyle(Color.secondary) }
                if chip.id == selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(chip.id == selected ? .isSelected : [])
    }
}
