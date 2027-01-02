import StreamCore
import SwiftUI

/// Kitaplık: favoriler, yarım kalanlar, izlenenler ve telefondaki videolar.
struct CollectionView: View {
    private enum Part: String, CaseIterable {
        case favorites = "Favoriler"
        case unfinished = "Devam et"
        case watched = "İzlediklerim"
        case downloads = "İndirilenler"
    }

    @Environment(AppModel.self) private var model
    @State private var part = Part.favorites

    private var items: [MediaItem] {
        switch part {
        case .favorites: model.favorites
        case .unfinished: model.continueWatching.map(\.item)
        case .watched: model.watched
        case .downloads: []
        }
    }

    var body: some View {
        List {
            Picker(tr("Bölüm"), selection: $part) {
                ForEach(Part.allCases, id: \.self) { Text($0.shownValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if part == .downloads { DownloadRows() }
            ForEach(MediaKind.allCases, id: \.self) { kind in
                let items = items.filter { $0.kind == kind }
                if !items.isEmpty {
                    Section(kind.title) {
                        ForEach(items) { MediaRow(item: $0) }
                    }
                }
            }
        }
        .toolbar {
            if part == .unfinished || part == .watched {
                ToolbarItem(placement: .topBarTrailing) { HistoryTimerMenu() }
            }
        }
        .overlay { if items.isEmpty, part != .downloads { empty } }
        .playsChannelsHere(title: tr("Kitaplık"))
    }

    @ViewBuilder
    private var empty: some View {
        switch part {
        case .favorites:
            ContentUnavailableView(
                tr("Favorin yok"), systemImage: "star",
                description: Text(tr("Bir kanalı, filmi veya diziyi açıp yıldıza dokun.")))
        case .unfinished:
            ContentUnavailableView(
                tr("Yarım kalan yok"), systemImage: "play.circle",
                description: Text(tr("İzlerken bıraktığın film ve diziler burada durur.")))
        case .watched:
            ContentUnavailableView(
                tr("Henüz bitirdiğin yok"), systemImage: "checkmark.circle",
                description: Text(tr("Sonuna kadar izlediğin film ve diziler burada durur.")))
        case .downloads:
            EmptyView()
        }
    }
}
