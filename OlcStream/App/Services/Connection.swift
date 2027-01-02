import Network
import Observation

/// İnternet var mı. İnternet kesikken hiçbir kanal açılmaz, kanalın yayını yok sanılmasın diye bakılır.
@MainActor
enum Connection {
    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.start(queue: .global(qos: .utility))
        return monitor
    }()

    /// İlk çağrıda telefonun yanıtı kısa süre beklenir.
    static func isOnline() async -> Bool {
        if monitor.currentPath.status != .satisfied { try? await Task.sleep(for: .milliseconds(500)) }
        return monitor.currentPath.status == .satisfied
    }
}

/// İnternet kesilince oynatıcılar nedenini yazar, gelince yayını yeniden açar.
@MainActor
@Observable
final class ConnectionState {
    static let shared = ConnectionState()

    private(set) var isOffline = false
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var change: Task<Void, Never>?

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            Task { @MainActor [weak self] in self?.changed(isOnline) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    /// Wi-Fi'dan mobil ağa geçerken bağlantı bir an kesilir, o kesinti sayılmaz.
    private func changed(_ isOnline: Bool) {
        change?.cancel()
        change = Task { [weak self] in
            try? await Task.sleep(for: .seconds(isOnline ? 0.5 : 2))
            guard !Task.isCancelled, let self, isOffline == isOnline else { return }
            isOffline = !isOnline
        }
    }
}
