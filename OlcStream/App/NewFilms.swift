import Foundation
import StreamCore

/// Yapımcıların resmi kanallarına sonradan eklenen filmler. Uygulama açıldıkça kendiliğinden bulunur.
@MainActor
@Observable
final class NewFilms {
    static let shared = NewFilms()

    private static let storageKey = "yeniFilmler"
    private static let limit = 200

    /// Kanal akışı yalnızca son 15 videoyu verdiği için bulunanlar saklanır.
    private(set) var films: [FilmFeed.Film]
    @ObservationIgnored private var checked: Date?

    private init() {
        let data = UserDefaults.standard.data(forKey: Self.storageKey)
        films = data.flatMap { try? JSONDecoder().decode([FilmFeed.Film].self, from: $0) } ?? []
    }

    var list: WebVideoList {
        WebVideoList(
            title: tr("Yeni eklenenler"), videos: films.map { WebVideo(id: $0.id, name: $0.title) })
    }

    /// Widget'tan açılan film. Listede henüz yoksa adsız açılır.
    func request(for id: String) -> WatchRequest {
        let known = FreeFilms.groups.flatMap(\.films).first { $0.id == id }?.title
        let video = WebVideo(id: id, name: known ?? films.first { $0.id == id }?.title ?? tr("Film"))
        return WatchRequest(video: video, list: WebVideoList(title: tr("Yeni filmler"), videos: [video]))
    }

    /// Bir kanala ulaşılamazsa diğerleri yine eklenir.
    func refresh() async {
        if let checked, checked.timeIntervalSinceNow > -3600 { return }
        let feed = FilmFeed(http: URLSessionFetcher())
        let found = await withTaskGroup(of: [FilmFeed.Film]?.self) { group in
            for channel in FilmFeed.producers {
                group.addTask { try? await feed.films(ofChannel: channel) }
            }
            var found: [FilmFeed.Film] = []
            for await films in group { found += films ?? [] }
            return found
        }
        guard !found.isEmpty else { return }
        checked = .now

        var known = Set(FreeFilms.groups.flatMap(\.films).map(\.id))
        let merged = (found + films).filter { known.insert($0.id).inserted }
        films = Array(merged.sorted { $0.published > $1.published }.prefix(Self.limit))
        if let data = try? JSONEncoder().encode(films) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
