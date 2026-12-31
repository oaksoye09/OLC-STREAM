import Foundation

/// Aynı kanalın farklı hesaplardaki yayınlarını aynı anda yoklar.
public enum StreamRace {
    /// İlk geçerli yanıtı veren adresin sırası. Süre dolarsa veya hiçbiri açılmazsa `nil`.
    ///
    /// Yalnızca HLS listeleri sorulur, çünkü bunlar küçük dosyalardır. Ham yayının sonu gelmez.
    public static func fastest(
        among urls: [URL], http: any HTTPFetching, limit: Duration = .seconds(3)
    ) async -> Int? {
        await withTaskGroup(of: Int?.self) { group in
            var running = 0
            for (index, url) in urls.enumerated() where url.pathExtension.lowercased() == "m3u8" {
                running += 1
                group.addTask {
                    let data = try? await http.data(from: url)
                    return data?.starts(with: Data("#EXTM3U".utf8)) == true ? index : nil
                }
            }
            guard running > 0 else { return nil }
            group.addTask {
                try? await Task.sleep(for: limit)
                return -1
            }
            defer { group.cancelAll() }
            while running > 0, let result = await group.next() {
                if let result { return result < 0 ? nil : result }
                running -= 1
            }
            return nil
        }
    }
}
