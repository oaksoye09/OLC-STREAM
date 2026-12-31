import Network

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
