import Foundation
import StreamCore

/// Radyoyu çalmadan o anki şarkının adını okur. Ad gelince bağlantı hemen bırakılır.
enum IcyTitle {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 12
        return URLSession(configuration: configuration)
    }()

    static func current(at url: URL) async -> String? {
        // HLS radyolar adı başka biçimde taşır.
        guard url.pathExtension.lowercased() != "m3u8" else { return nil }
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        guard let (bytes, response) = try? await session.bytes(for: request) else { return nil }
        defer { bytes.task.cancel() }
        guard let interval = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "icy-metaint").flatMap({ Int($0) }),
            var reader = IcyReader(interval: interval)
        else { return nil }
        do {
            for try await byte in bytes {
                if let title = reader.read(byte) { return title.isEmpty ? nil : title }
            }
        } catch {}
        return nil
    }
}
