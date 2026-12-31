import Foundation
import Observation
import StreamCore
import SwiftUI

/// İzleme istatistiklerini toplar ve telefonda saklar.
@MainActor
@Observable
final class WatchCounter {
    static let shared = WatchCounter()
    private(set) var stats: WatchStats
    @ObservationIgnored private let file = LibraryStore.live.folder.appending(path: "istatistik.json")

    private init() {
        stats = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(WatchStats.self, from: $0) } ?? WatchStats()
    }

    func add(_ seconds: Double, kind: MediaKind, name: String) {
        stats.add(seconds, kind: kind, name: name)
        save()
    }

    func reset() {
        stats = WatchStats()
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(stats).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    #if DEBUG
    /// Ekran görüntüsü için.
    func show(_ sample: WatchStats) { stats = sample }
    #endif
}

extension View {
    /// Ekran açık ve yayın oynuyorken geçen süreyi istatistiğe yazar.
    func countsWatching(_ kind: MediaKind?, name: String, isPlaying: @escaping @MainActor () -> Bool) -> some View {
        task(id: "\(kind?.rawValue ?? "")-\(name)") {
            while !Task.isCancelled {
                let start = ContinuousClock.now
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let kind, isPlaying() else { continue }
                // Uygulama askıya alındıysa aradaki süre izlenmiş sayılmaz.
                let passed = start.duration(to: .now) / .seconds(1)
                WatchCounter.shared.add(min(passed, 20), kind: kind, name: name)
            }
        }
    }
}
