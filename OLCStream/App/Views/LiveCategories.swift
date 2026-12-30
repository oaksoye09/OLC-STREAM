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
    @State private var chosen: String?
    /// Kanallar sürüklenerek diziliyor.
    @State private var isArranging = false

    private static var featuredID: String { "one-cikanlar" }
    private static var favoritesID: String { "favoriler" }

    private var favorites: [MediaItem] { model.favorites.filter { $0.kind == .live } }

    private var chips: [Chip] {
        var chips = [Chip(id: Self.featuredID, title: "Oynayan filmler", symbol: "film")]
        if !favorites.isEmpty { chips.append(Chip(id: Self.favoritesID, title: "Favoriler", symbol: "star.fill")) }
        return chips + groups.map { group in
            Chip(id: group.group.rawValue, title: group.group.rawValue, count: group.channels.count)
        }
    }

    private var startGroup: String {
        let playing = start.flatMap { start in
            groups.first { $0.group != .radio && $0.channels.contains { $0.id == start.id } }
                ?? groups.first { $0.group != .radio && $0.sections.contains { $0.items.contains { $0.id == start.id } } }
        }
        let first = groups.first { $0.group != .radio }
        return (playing ?? first)?.group.rawValue ?? Self.featuredID
    }

    var body: some View {
        let chips = self.chips
        // Hesap gizlenince ya da favoriler boşalınca seçili kategori kalkmış olabilir.
        let selected = chips.contains { $0.id == chosen } ? chosen ?? startGroup : startGroup
        let group = groups.first { $0.group.rawValue == selected }
        VStack(spacing: 0) {
            ChipStrip(chips: chips, selected: selected, choose: { choose($0) }, openMultiScreen: openMultiScreen) {
                arrangeButton(group)
            }
            // Yenileme yalnızca listeye verilir, yoksa kategori sırası da aşağı çekilip yenileniyor.
            page(selected, group).refreshable { await model.load(.live) }
        }
        .onAppear {
            guard chosen == nil else { return }
            let returns = opening == .lastCategory && groups.contains { $0.group.rawValue == lastCategory }
            chosen = returns ? lastCategory : startGroup
        }
    }

    @ViewBuilder
    private func page(_ selected: String, _ group: Catalog.LiveSection?) -> some View {
        if let group, group.group == .radio {
            // Bütün hesapların radyoları da kanallar gibi tek listede, alfabetik.
            AccountRadioList(items: group.channels, title: group.group.rawValue)
        } else if let group {
            // Bütün hesapların o türdeki kanalları tek listede. Başka kategoriye geçince liste baştan başlar.
            GroupChannels(group: group, isArranging: isArranging).id(selected)
        } else if selected == Self.favoritesID {
            List { ChannelCards(channels: favorites) }.cardList()
        } else {
            OnAirFilms()
        }
    }

    /// Kanalları sürükleme yalnızca bir kategorinin bütün kanalları görünürken açılır, süzülmüş listede yerler şaşar.
    @ViewBuilder
    private func arrangeButton(_ group: Catalog.LiveSection?) -> some View {
        if isArranging {
            Button("Bitti", systemImage: "checkmark") { withAnimation { isArranging = false } }
        } else {
            Menu {
                if let group, group.group != .radio {
                    Button("Kanalları sırala", systemImage: "line.3.horizontal") { withAnimation { isArranging = true } }
                    if !model.channelOrder(in: group.group).isEmpty {
                        Button("Kanalları ilk sırasına döndür", systemImage: "arrow.uturn.backward") {
                            withAnimation { model.setChannelOrder([], in: group.group) }
                        }
                    }
                }
                Button("Kategorileri sırala", systemImage: "square.grid.2x2", action: arrange)
            } label: {
                Image(systemName: "arrow.up.arrow.down").frame(width: 20, height: 20)
            }
            .accessibilityLabel("Sırala")
        }
    }

    private func choose(_ id: String) {
        guard id != chosen else { return }
        chosen = id
        isArranging = false
        if id == Self.favoritesID {
            play(favorites)
        } else if let group = groups.first(where: { $0.group.rawValue == id }), group.group != .radio {
            lastCategory = id
            play(group.channels.arranged(by: model.channelOrder(in: group.group), id: \.id))
        }
    }

    /// Kategorinin ilk kanalı üstte açılır. İzlenen kanal zaten o kategorideyse ya da radyo çalıyorsa bölünmez.
    private func play(_ channels: [MediaItem]) {
        guard startsChannel, !radio.isOn, !FloatingTour.shared.isOn, let first = channels.first,
            !channels.contains(where: { $0.id == channelHere })
        else { return }
        opensHere?(first)
    }
}

private struct GroupChannels: View {
    @Environment(AppModel.self) private var model
    let group: Catalog.LiveSection
    let isArranging: Bool

    var body: some View {
        let order = model.channelOrder(in: group.group)
        let channels = group.channels.arranged(by: order, id: \.id)
        List {
            Section {
                ChannelCards(channels: channels, move: isArranging ? { from, to in
                    model.setChannelOrder(channels.movedOrder(from: from, to: to, stored: order.count, id: \.id), in: group.group)
                } : nil)
            } footer: {
                if hasActors { Text("Oyuncu fotoğrafları: Vikipedi, Wikimedia Commons") }
            }
        }
        .cardList()
        .environment(\.editMode, .constant(isArranging ? .active : .inactive))
        .task {
            for section in group.sections where ActorPhotos.isActorCategory(section.category.name) {
                await ActorPortraits.shared.load(section.items.map(\.name))
            }
        }
    }

    private var hasActors: Bool { group.sections.contains { ActorPhotos.isActorCategory($0.category.name) } }
}

struct Chip: Identifiable {
    let id: String
    let title: String
    var symbol: String?
    var count: Int?
}

/// Yana kayan seçim düğmeleri. Sağında hepsini alt alta gösteren menü ve sıralama durur.
struct ChipStrip<Arrange: View>: View {
    let chips: [Chip]
    let selected: String
    let choose: (String) -> Void
    let openMultiScreen: () -> Void
    @ViewBuilder let arrange: Arrange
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
                Button { showsAll = true } label: {
                    Image(systemName: "list.bullet").frame(width: 20, height: 20)
                }
                .accessibilityLabel("Bütün kategoriler")
                arrange.labelStyle(.iconOnly)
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
    let openMultiScreen: () -> Void
    @State private var query = ""

    private var found: [Chip] {
        let key = query.searchKey
        return key.isEmpty ? chips : chips.filter { $0.title.searchKey.contains(key) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section { ForEach(found) { row($0) } }
                if query.isEmpty {
                    Button("Çoklu ekran", systemImage: "rectangle.split.2x2") {
                        dismiss()
                        openMultiScreen()
                    }
                }
            }
            .overlay { if found.isEmpty { ContentUnavailableView.search(text: query) } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Kategori ara")
            .navigationTitle("Kategoriler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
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
