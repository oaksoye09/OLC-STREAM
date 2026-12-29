import StreamCore
import SwiftUI

/// Canlı'nın ilk sayfası: kategoriler üstte yana kayar, seçilenin kanalları altında listelenir.
struct LiveCategories<Featured: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @Environment(\.opensChannelHere) private var opensHere
    @Environment(\.channelHere) private var channelHere
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""
    @AppStorage(LiveSettings.startsChannel) private var startsChannel = true
    let groups: [Catalog.LiveSection]
    /// Sayfa açılırken bu kanalın kategorisi seçili gelir.
    let start: MediaItem?
    @ViewBuilder let featured: Featured
    @State private var chosen: String?
    /// Grubun içindeki kategori. Boşsa grubun bütün kanalları görünür.
    @State private var category: String?

    private static var featuredID: String { "one-cikanlar" }
    private static var favoritesID: String { "favoriler" }
    private static var recentsID: String { "son-izlenenler" }

    private var favorites: [MediaItem] { model.favorites.filter { $0.kind == .live } }

    private var chips: [Chip] {
        var chips = [Chip(id: Self.featuredID, title: "Öne çıkanlar", symbol: "sparkles")]
        if !favorites.isEmpty { chips.append(Chip(id: Self.favoritesID, title: "Favoriler", symbol: "star.fill")) }
        if !model.recents.isEmpty { chips.append(Chip(id: Self.recentsID, title: "Son izlenenler", symbol: "clock")) }
        return chips + groups.map { group in
            Chip(id: group.group.rawValue, title: group.group.rawValue, count: group.sections.reduce(0) { $0 + $1.items.count })
        }
    }

    private var startGroup: String {
        let playing = start.flatMap { start in
            groups.first { $0.group != .radio && $0.sections.contains { $0.items.contains { $0.id == start.id } } }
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
            ChipStrip(chips: chips, selected: selected) { choose($0) }
            if let group, group.group != .radio, group.sections.count > 1 {
                ChipStrip(chips: categoryChips(group), selected: shownCategory(in: group)?.id ?? "") { chooseCategory($0, in: group) }
                    .controlSize(.small)
            }
            page(selected, group)
        }
        .onAppear { if chosen == nil { chosen = startGroup } }
    }

    private func categoryChips(_ group: Catalog.LiveSection) -> [Chip] {
        [Chip(id: "", title: "Hepsi")] + group.sections.map { Chip(id: $0.id, title: $0.category.name, count: $0.items.count) }
    }

    private func shownCategory(in group: Catalog.LiveSection) -> Catalog.Section? {
        group.sections.first { $0.id == category }
    }

    @ViewBuilder
    private func page(_ selected: String, _ group: Catalog.LiveSection?) -> some View {
        if let group, group.group == .radio {
            List { CategoryLinks(sections: group.sections) }.listStyle(.insetGrouped)
        } else if let group {
            let section = shownCategory(in: group)
            ChannelList(title: section?.category.name ?? selected, sections: section.map { [$0] } ?? group.sections)
                // Başka kategoriye geçince liste baştan başlar.
                .id("\(selected)-\(section?.id ?? "")")
        } else if selected == Self.favoritesID {
            List(favorites) { MediaRow(item: $0) }.listStyle(.insetGrouped)
        } else if selected == Self.recentsID {
            List {
                Section {
                    ForEach(model.recents) { MediaRow(item: $0) }
                } header: {
                    HStack {
                        Spacer()
                        ClearRecentsButton().textCase(nil)
                    }
                }
            }
            .listStyle(.insetGrouped)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) { featured }.padding(.vertical)
            }
        }
    }

    private func choose(_ id: String) {
        guard id != chosen else { return }
        chosen = id
        category = nil
        if id == Self.favoritesID {
            play(favorites)
        } else if let group = groups.first(where: { $0.group.rawValue == id }), group.group != .radio {
            if group.sections.count == 1, let only = group.sections.first { lastCategory = only.id }
            play(group.sections.flatMap(\.items))
        }
    }

    private func chooseCategory(_ id: String, in group: Catalog.LiveSection) {
        category = id.isEmpty ? nil : id
        guard let section = shownCategory(in: group) else { return }
        lastCategory = section.id
        play(section.items)
    }

    /// Kategorinin ilk kanalı üstte açılır. İzlenen kanal zaten o kategorideyse ya da radyo çalıyorsa bölünmez.
    private func play(_ channels: [MediaItem]) {
        guard startsChannel, !radio.isOn, !FloatingTour.shared.isOn, let first = channels.first,
            !channels.contains(where: { $0.id == channelHere })
        else { return }
        opensHere?(first)
    }
}

private struct ChannelList: View {
    let title: String
    let sections: [Catalog.Section]

    var body: some View {
        let channels = self.channels
        List {
            NewestRow(channels: channels)
            Section {
                ForEach(channels) { MediaRow(item: $0) }
            } footer: {
                if ActorPhotos.isActorCategory(title) { Text("Oyuncu fotoğrafları: Vikipedi, Wikimedia Commons") }
            }
        }
        .listStyle(.insetGrouped)
        .task {
            if ActorPhotos.isActorCategory(title) { await ActorPortraits.shared.load(channels.map(\.name)) }
        }
    }

    /// Aynı kanal iki kategoride de olabilir.
    private var channels: [MediaItem] {
        guard sections.count > 1 else { return sections.first?.items ?? [] }
        var seen = Set<String>()
        return sections.flatMap(\.items).filter { seen.insert($0.id).inserted }
    }
}

struct Chip: Identifiable {
    let id: String
    let title: String
    var symbol: String?
    var count: Int?
}

/// Yana kayan seçim düğmeleri. Sağdaki menü hepsini alt alta gösterir.
struct ChipStrip: View {
    let chips: [Chip]
    let selected: String
    let choose: (String) -> Void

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
                .onAppear { proxy.scrollTo(selected, anchor: .center) }
                .onChange(of: selected) { withAnimation(.snappy) { proxy.scrollTo(selected, anchor: .center) } }
            }
            Menu {
                ForEach(chips) { chip in
                    Button { choose(chip.id) } label: {
                        if chip.id == selected { Label(chip.title, systemImage: "checkmark") } else { Text(chip.title) }
                    }
                }
            } label: {
                Image(systemName: "list.bullet").frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Bütün kategoriler")
            .padding(.trailing, 8)
        }
        .font(.subheadline.weight(.medium))
        .frame(height: 48)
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
