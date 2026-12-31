import Foundation
import Observation
import StreamCore

/// Platform simgelerinin adresleri. Haftada bir yenilenir, arada telefonda saklanan kullanılır.
@MainActor
@Observable
final class PlatformIcons {
    static let shared = PlatformIcons()

    private static let storageKey = "platformSimgeleri"
    private static let dateKey = "platformSimgeZamani"

    private(set) var urls: [String: URL]
    @ObservationIgnored private var isLoading = false

    private init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.storageKey) as? [String: String]
        urls = (saved ?? [:]).compactMapValues(URL.init(string:))
    }

    func refresh() async {
        let defaults = UserDefaults.standard
        let last = defaults.object(forKey: Self.dateKey) as? Date ?? .distantPast
        guard !isLoading, urls.isEmpty || Date.now.timeIntervalSince(last) > 7 * 24 * 60 * 60 else { return }
        isLoading = true
        defer { isLoading = false }
        let found = await Platform.icons(http: URLSessionFetcher())
        guard !found.isEmpty else { return }
        urls.merge(found) { $1 }
        defaults.set(urls.mapValues(\.absoluteString), forKey: Self.storageKey)
        defaults.set(Date.now, forKey: Self.dateKey)
    }
}
