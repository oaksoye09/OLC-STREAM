import StreamCore
import SwiftUI

/// Klasik arayüzde kategori olmayan klasörler.
enum Folder: Hashable {
    case favorites
    case history
    case newest
    case filmsOnAir
    /// Canlı'nın ana kategorisi.
    case group(String)
}

/// Klasik arayüz: kategoriler iki sütun klasör kutusudur, dokununca içi açılır.
struct ClassicFolders: View {
    @Environment(AppModel.self) private var model
    let kind: MediaKind
    let catalog: Catalog
    /// Yalnızca Canlı'da doludur.
    let groups: [Catalog.LiveSection]
    let genres: [Catalog.GenreGroup]
    let sections: [Catalog.Section]
    let arrange: () -> Void
    let openMultiScreen: () -> Void
    @State private var names = Names.shared
    @State private var edited: SmartList?

    private static let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    private var favorites: [MediaItem] { model.favorites.filter { $0.kind == kind } }
    private var history: [MediaItem] { model.recents.filter { $0.kind == kind } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                shortcuts
                if kind == .live { liveFolders } else { filmFolders }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .refreshable { await model.load(kind) }
        .navigationDestination(for: Folder.self) { page($0) }
        .sheet(item: $edited) { SmartListEditor(list: $0, isNew: true).modifier(MenuTint()) }
    }

    private var shortcuts: some View {
        LazyVGrid(columns: Self.columns, spacing: 10) {
            NavigationLink(value: Folder.favorites) {
                FolderCard(title: kind == .live ? tr("Favori kanallar") : tr("Favoriler"), symbol: "star.fill", tint: .yellow, count: favorites.count, kind: kind)
            }
            NavigationLink(value: Folder.history) {
                FolderCard(title: historyTitle, symbol: "clock.arrow.circlepath", tint: .yellow, kind: kind)
            }
            if kind == .live {
                NavigationLink(value: Folder.filmsOnAir) {
                    FolderCard(title: tr("Oynayan filmler"), symbol: "film", tint: .yellow, kind: kind)
                }
                Button(action: openMultiScreen) {
                    FolderCard(title: tr("Çoklu ekran"), symbol: "rectangle.split.2x2", tint: .cyan, kind: kind)
                }
            } else {
                NavigationLink(value: Folder.newest) {
                    FolderCard(title: newestTitle, symbol: "sparkles", tint: .yellow, kind: kind)
                }
                Button { edited = SmartList(name: "", kind: kind) } label: {
                    FolderCard(title: tr("Akıllı liste ekle"), symbol: "plus.circle.fill", tint: .cyan, kind: kind)
                }
                ForEach(names.lists.filter { $0.kind == kind }) { list in
                    NavigationLink(value: list) {
                        FolderCard(title: list.name, symbol: "wand.and.stars", tint: .cyan, kind: kind)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var liveFolders: some View {
        FolderGroup(title: tr("Kategoriler"), arrange: arrange) {
            ForEach(groups) { group in
                NavigationLink(value: Folder.group(group.id)) {
                    FolderCard(title: group.shownTitle, count: group.channels.count, kind: kind)
                }
            }
        }
    }

    @ViewBuilder
    private var filmFolders: some View {
        if !genres.isEmpty {
            FolderGroup(title: tr("Türler"), arrange: nil) {
                ForEach(genres) { group in
                    NavigationLink(value: group.genre) {
                        FolderCard(title: group.genre.shownValue, count: group.items.count, kind: kind)
                    }
                }
            }
        }
        FolderGroup(title: tr("Kategoriler"), arrange: arrange) {
            ForEach(sections) { section in
                NavigationLink(value: section.category) {
                    FolderCard(title: section.category.shownName, count: section.items.count, kind: kind)
                }
            }
        }
    }

    private var historyTitle: String {
        switch kind {
        case .live: tr("Son izlenen kanallar")
        case .movie: tr("Film geçmişi")
        case .series: tr("Dizi geçmişi")
        }
    }

    private var newestTitle: String { kind == .movie ? tr("Son eklenen filmler") : tr("Son eklenen diziler") }

    @ViewBuilder
    private func page(_ folder: Folder) -> some View {
        switch folder {
        case .favorites: CategoryView(title: kind == .live ? tr("Favori kanallar") : tr("Favoriler"), items: favorites)
        case .history: CategoryView(title: historyTitle, items: history)
        case .newest: CategoryView(title: newestTitle, items: catalog.newest)
        case .filmsOnAir:
            OnAirFilms()
                .navigationTitle(tr("Oynayan filmler"))
                .navigationBarTitleDisplayMode(.inline)
        case .group(let id):
            if let group = groups.first(where: { $0.id == id }) { LiveFolderPage(group: group) }
        }
    }
}

/// Canlı'daki bir klasörün kanalları. Dokunulan kanal listenin üstünde açılır.
private struct LiveFolderPage: View {
    let group: Catalog.LiveSection
    @AppStorage(LiveSettings.lastCategory) private var lastCategory = ""
    @AppStorage(LiveSettings.startsChannel) private var startsChannel = true

    var body: some View {
        Group {
            if group.group == .radio {
                AccountRadioList(items: group.channels, title: group.title)
                    .navigationTitle(group.shownTitle)
                    .navigationBarTitleDisplayMode(.inline)
            } else {
                GroupChannels(group: group).playsChannelsHere(title: group.shownTitle, first: first)
            }
        }
        .onAppear { lastCategory = group.id }
    }

    /// Çalan radyo ve küçük pencere bölünmez.
    private var first: MediaItem? {
        guard startsChannel, !RadioPlayer.shared.isOn, !FloatingTour.shared.isOn else { return nil }
        let channels = FilmChannelOrder.shared.arranged(group)
        return channels.prefix(20).first { !OffAirScreen.isKnown($0.id) } ?? channels.first
    }
}

private struct FolderGroup<Cards: View>: View {
    let title: String
    let arrange: (() -> Void)?
    @ViewBuilder let cards: Cards

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let arrange {
                    Group {
                        CategoryLockButton()
                        Button(tr("Sırala"), systemImage: "arrow.up.arrow.down", action: arrange)
                    }
                    .labelStyle(.iconOnly)
                    .font(.subheadline.weight(.medium))
                    .glassButton()
                    .controlSize(.small)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) { cards }
                .buttonStyle(.plain)
        }
    }
}

private struct FolderCard: View {
    let title: String
    var symbol = "folder.fill"
    var tint: Color?
    var count: Int?
    let kind: MediaKind

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(2).minimumScaleFactor(0.85)
                if kind == .live, let count {
                    Text(tr("\(count) kanal")).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if kind != .live, let count {
                Text(count, format: .number).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
