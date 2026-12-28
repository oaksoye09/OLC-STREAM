import StreamCore
import SwiftUI

/// Uygulama açılınca, son bakıştan sonra hesaplara eklenen film ve dizileri gösterir.
struct NewContentNotice: ViewModifier {
    static let enabledKey = "yeniIcerikPenceresi"
    private static let dateKeys: [MediaKind: String] = [.movie: "yeniIcerikFilm", .series: "yeniIcerikDizi"]

    fileprivate struct Found: Identifiable {
        let id = UUID()
        var counts: [MediaKind: Int] = [:]
        var items: [MediaItem] = []
        var total: Int { counts.values.reduce(0, +) }
    }

    @Environment(AppModel.self) private var model
    @AppStorage(NewContentNotice.enabledKey) private var isEnabled = true
    @State private var hasChecked = false
    @State private var found: Found?

    func body(content: Content) -> some View {
        content
            .sheet(item: $found) { NewContentSheet(found: $0) }
            .task(id: model.lastRefresh) { await check() }
    }

    private func check() async {
        guard isEnabled, !hasChecked, model.lastRefresh != nil else { return }
        // Bütün hesapların listesi gelene kadar beklenir.
        for _ in 0..<60 {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if !model.isLoading(.movie), !model.isLoading(.series) { break }
        }
        guard !model.isLoading(.movie), !model.isLoading(.series) else { return }
        hasChecked = true
        var result = Found()
        var dates: [(key: String, date: Int)] = []
        for kind in [MediaKind.movie, .series] {
            guard let catalog = model.catalog(of: kind), let key = Self.dateKeys[kind],
                let newest = catalog.newest.first?.addedAt
            else { continue }
            let last = UserDefaults.standard.object(forKey: key) as? Int
            dates.append((key, max(newest, last ?? 0)))
            // İlk açılışta eldeki içerik yeni sayılmaz.
            guard let last else { continue }
            let new = await Self.added(to: catalog, after: last)
            result.counts[kind] = new.count
            result.items += new.prefix(12)
        }
        // İzlerken pencere açılmaz, bir sonraki açılışta gösterilir.
        guard result.total == 0 || (PlayerPresence.shared.openPlayers == 0 && AppLinks.shared.destination == nil) else { return }
        for (key, date) in dates { UserDefaults.standard.set(date, forKey: key) }
        if result.total > 0 { found = result }
    }

    @concurrent
    private nonisolated static func added(to catalog: Catalog, after date: Int) async -> [MediaItem] {
        catalog.added(after: date)
    }
}

private struct NewContentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let found: NewContentNotice.Found

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 6) {
                        Text("\(found.total) yeni içerik eklendi")
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        Text(detail).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(found.items) { PosterCell(item: $0).frame(width: 150) }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical)
            }
            .mediaDestinations()
            .toolbar { Button("Kapat") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }

    private var detail: String {
        [(found.counts[.movie] ?? 0, "film"), (found.counts[.series] ?? 0, "dizi")]
            .filter { $0.0 > 0 }.map { "\($0.0.formatted()) \($0.1)" }.joined(separator: ", ")
    }
}
