import StreamCore
import SwiftUI

/// Son bakıştan sonra hesaplara eklenen, henüz gösterilmemiş film ve diziler.
/// Listeler yenilenince saklanır, böylece pencere sunucu beklenmeden uygulama açılır açılmaz gelir.
struct WaitingContent: Codable, Identifiable {
    private(set) var id = UUID()
    private var films = 0
    private var shows = 0
    fileprivate private(set) var items: [MediaItem] = []

    var total: Int { films + shows }

    fileprivate var detail: String {
        [(films, tr("film")), (shows, tr("dizi"))]
            .filter { $0.0 > 0 }.map { "\($0.0.formatted()) \($0.1)" }.joined(separator: ", ")
    }

    private static let dateKeys: [MediaKind: String] = [.movie: "yeniIcerikFilm", .series: "yeniIcerikDizi"]
    private static var file: URL { .cachesDirectory.appending(path: "yeni-icerik.json") }

    @MainActor static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: NewContentNotice.enabledKey) as? Bool ?? true
    }

    static var saved: WaitingContent? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(WaitingContent.self, from: $0) }
    }

    static func clear() { try? FileManager.default.removeItem(at: file) }

    /// Yenilenen listelerdeki yenileri bekleyenlere ekler.
    @MainActor static func collect(from model: AppModel) async {
        guard !model.isChildMode else { return }
        await note(model)
        // Ana sayfadaki yenilerin afişleri de sonraki açılışta hazır olur.
        let newest = [MediaKind.movie, .series].flatMap { (model.catalog(of: $0)?.newest ?? []).prefix(15) }
        await PictureCache.prepare(newest.compactMap { model.artworkURL(of: $0) })
    }

    @MainActor private static func note(_ model: AppModel) async {
        guard isEnabled else { return }
        // M3U adresleri parola içerebildiği için telefona ayrıca yazılmaz.
        let playlists = Set(model.sources.filter { $0.kind == .playlistURL || $0.kind == .playlistFile }.map(\.id))
        for kind in [MediaKind.movie, .series] {
            guard let catalog = model.catalog(of: kind), let key = dateKeys[kind], let newest = catalog.newest.first?.addedAt
            else { continue }
            let last = UserDefaults.standard.object(forKey: key) as? Int
            // İlk açılışta eldeki içerik yeni sayılmaz.
            guard let last else {
                UserDefaults.standard.set(newest, forKey: key)
                continue
            }
            guard newest > last else { continue }
            let new = await added(to: catalog, after: last)
            // Bu sırada başka bir yenileme aynı içeriği eklemiş olabilir.
            guard !Task.isCancelled, UserDefaults.standard.object(forKey: key) as? Int == last else { continue }
            var waiting = saved ?? WaitingContent()
            if kind == .movie { waiting.films += new.count } else { waiting.shows += new.count }
            let shown = new.filter { !($0.sourceID.map(playlists.contains) ?? false) }.prefix(12)
            let others = waiting.items.filter { $0.kind != kind }
            let same = (Array(shown) + waiting.items.filter { $0.kind == kind }).prefix(12)
            waiting.items = kind == .movie ? same + others : others + same
            guard let data = try? JSONEncoder().encode(waiting), (try? data.write(to: file, options: .atomic)) != nil else { continue }
            UserDefaults.standard.set(newest, forKey: key)
        }
    }

    @concurrent
    private nonisolated static func added(to catalog: Catalog, after date: Int) async -> [MediaItem] {
        catalog.added(after: date)
    }

    /// Bu arada gizlenen, kilitlenen veya kaldırılan hesaptan gelenler gösterilmez.
    @MainActor fileprivate func known(to model: AppModel) -> WaitingContent {
        var copy = self
        copy.items = items.filter { model.catalog(of: $0.kind)?.item(id: $0.id) != nil }
        return copy
    }
}

/// Uygulama açılınca, son bakıştan sonra hesaplara eklenen film ve dizileri gösterir.
struct NewContentNotice: ViewModifier {
    static let enabledKey = "yeniIcerikPenceresi"

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var found: WaitingContent?

    func body(content: Content) -> some View {
        content
            .sheet(item: $found) { NewContentSheet(found: $0) }
            .task(id: scenePhase) { if scenePhase == .active { await show() } }
            .task(id: model.lastRefresh) { await collect() }
    }

    /// Uygulama açıkken bulunanlar o an araya girmez, sonraki girişte gelir.
    private func show() async {
        guard WaitingContent.isEnabled, found == nil, let waiting = WaitingContent.saved else { return }
        // Açılış sahnesi ve telefondaki kısa liste beklenir.
        var isReady = false
        for _ in 0..<150 {
            isReady = OpeningScene.isOver && waiting.items.allSatisfy { model.catalog(of: $0.kind) != nil }
            if isReady { break }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
        }
        // İzlerken pencere açılmaz, bir sonraki girişte gösterilir.
        guard isReady, PlayerPresence.shared.openPlayers == 0, AppLinks.shared.destination == nil else { return }
        let known = waiting.known(to: model)
        WaitingContent.clear()
        if !known.items.isEmpty { found = known }
    }

    private func collect() async {
        guard model.lastRefresh != nil else { return }
        // Bütün hesapların listesi gelene kadar beklenir.
        for _ in 0..<60 {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if !model.isLoading(.movie), !model.isLoading(.series) { return await WaitingContent.collect(from: model) }
        }
    }
}

private struct NewContentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let found: WaitingContent

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 6) {
                        Text(tr("\(found.total) yeni içerik eklendi"))
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        Text(found.detail).foregroundStyle(.secondary)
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
            .toolbar { Button(tr("Kapat")) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
