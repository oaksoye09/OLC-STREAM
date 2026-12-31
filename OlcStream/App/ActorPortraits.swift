import Foundation
import StreamCore

/// Oyuncu kanallarında sağlayıcının yazılı simgesi yerine gösterilen portreler.
@MainActor
@Observable
final class ActorPortraits {
    static let shared = ActorPortraits()

    private static let storageKey = "oyuncuPortreleri"

    private(set) var photos: [String: URL]
    /// Bu açılışta sorulanlar. Fotoğrafı olmayan adlar her girişte yeniden sorulmaz.
    @ObservationIgnored private var asked = Set<String>()

    private init() {
        let data = UserDefaults.standard.data(forKey: Self.storageKey)
        photos = data.flatMap { try? JSONDecoder().decode([String: URL].self, from: $0) } ?? [:]
    }

    /// Vikipedi'ye ulaşılamazsa sağlayıcının simgesi kalır.
    func load(_ names: [String]) async {
        let missing = names.filter { photos[$0] == nil && !asked.contains($0) }
        guard !missing.isEmpty,
            let found = try? await ActorPhotos(http: URLSessionFetcher()).photos(for: missing)
        else { return }
        asked.formUnion(missing)
        guard !found.isEmpty else { return }
        photos.merge(found) { $1 }
        if let data = try? JSONEncoder().encode(photos) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
