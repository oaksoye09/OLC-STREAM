import StreamCore
import SwiftUI

/// Kitaplık: favoriler, yarım kalanlar ve izlenenler.
struct CollectionView: View {
    private enum Part: String, CaseIterable {
        case favorites = "Favoriler"
        case unfinished = "Devam et"
        case watched = "İzlediklerim"
    }

    @Environment(AppModel.self) private var model
    @State private var part = Part.favorites

    private var items: [MediaItem] {
        switch part {
        case .favorites: model.favorites
        case .unfinished: model.progress.continueWatching.map(\.item)
        case .watched: model.progress.watched
        }
    }

    var body: some View {
        List {
            Picker("Bölüm", selection: $part) {
                ForEach(Part.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            ForEach(MediaKind.allCases, id: \.self) { kind in
                let items = items.filter { $0.kind == kind }
                if !items.isEmpty {
                    Section(kind.title) {
                        ForEach(items) { MediaRow(item: $0) }
                    }
                }
            }
        }
        .overlay { if items.isEmpty { empty } }
        .navigationTitle("Kitaplık")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var empty: some View {
        switch part {
        case .favorites:
            ContentUnavailableView(
                "Favorin yok", systemImage: "star",
                description: Text("Bir kanalı, filmi veya diziyi açıp yıldıza dokun."))
        case .unfinished:
            ContentUnavailableView(
                "Yarım kalan yok", systemImage: "play.circle",
                description: Text("İzlerken bıraktığın film ve diziler burada durur."))
        case .watched:
            ContentUnavailableView(
                "Henüz bitirdiğin yok", systemImage: "checkmark.circle",
                description: Text("Sonuna kadar izlediğin film ve diziler burada durur."))
        }
    }
}
