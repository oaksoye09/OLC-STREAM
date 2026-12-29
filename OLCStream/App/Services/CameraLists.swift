import Foundation
import StreamCore

/// Yol kameralarının listeleri. Kaliforniya'nınkiler ikişer megabayttır, bu yüzden telefonda tutulur:
/// sayfa son bilinen listeyle hemen açılır, eskiyse arkadan yenilenir.
actor CameraLists {
    static let shared = CameraLists()

    private struct Saved: Codable {
        let date: Date
        let cameras: [TrafficCamera]
    }

    private static let folder = URL.cachesDirectory.appending(path: "kameralar", directoryHint: .isDirectory)
    private let http = URLSessionFetcher()
    private var lists: [CameraRegion: Saved] = [:]
    private var loading: [CameraRegion: Task<[TrafficCamera], any Error>] = [:]

    private static func file(of region: CameraRegion) -> URL { folder.appending(path: "\(region).json") }

    /// Telefonda kayıtlı liste, hiç indirilmediyse `nil`.
    func known(_ region: CameraRegion) -> [TrafficCamera]? { saved(region)?.cameras }

    /// Altı saatten yeni liste yeniden indirilmez.
    func latest(_ region: CameraRegion) async throws -> [TrafficCamera] {
        if let saved = saved(region), saved.date.timeIntervalSinceNow > -6 * 60 * 60 { return saved.cameras }
        if let task = loading[region] { return try await task.value }
        let task = Task { [http] in try await region.cameras(http: http) }
        loading[region] = task
        defer { loading[region] = nil }
        let cameras = try await task.value
        let saved = Saved(date: .now, cameras: cameras)
        lists[region] = saved
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: Self.file(of: region), options: .atomic)
        return cameras
    }

    private func saved(_ region: CameraRegion) -> Saved? {
        if let list = lists[region] { return list }
        let list = (try? Data(contentsOf: Self.file(of: region))).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        lists[region] = list
        return list
    }
}
