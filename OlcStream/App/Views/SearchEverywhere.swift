import StreamCore
import SwiftUI

/// Bütün hesapların kanallarında, filmlerinde ve dizilerinde birden arar.
struct SearchEverywhere: View {
    private static let limit = 40

    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var found: [Results]?

    private struct Results: Identifiable {
        let kind: MediaKind
        let items: [MediaItem]
        var id: MediaKind { kind }
    }

    var body: some View {
        Group {
            if let found {
                if found.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List {
                        ForEach(found) { results in
                            Section(results.kind.title) { ForEach(results.items) { MediaRow(item: $0) } }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            } else {
                ContentUnavailableView(
                    tr("Hepsinde ara"), systemImage: "magnifyingglass",
                    description: Text(tr("Kanal, film ya da dizi adı yaz.")))
            }
        }
        .navigationTitle(tr("Ara"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Kanal, film, dizi"))
        .autocorrectionDisabled()
        .task(id: query) { await search() }
    }

    private func search() async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            found = nil
            return
        }
        // Yazarken her harfte bütün listeler taranmaz.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        var all: [Results] = []
        for kind in MediaKind.allCases {
            guard let catalog = model.catalog(of: kind) else { continue }
            let items = Array(catalog.oncePerTitle(catalog.search(query)).prefix(Self.limit))
            if !items.isEmpty { all.append(Results(kind: kind, items: items)) }
        }
        found = all
    }
}
