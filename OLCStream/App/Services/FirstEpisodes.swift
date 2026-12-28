import StreamCore

/// Kartlarda oynayan ilk bölümler. Sıradaki kartınki önceden sorulur, kart gelince beklenmez.
@MainActor
enum FirstEpisodes {
    private static var searches: [String: Task<Episode?, Never>] = [:]

    static func episode(of series: MediaItem, model: AppModel) async -> Episode? {
        let search = searches[series.id] ?? Task { await find(series, model: model) }
        searches[series.id] = search
        let episode = await search.value
        // Yanıt vermeyen hesaba sonra yeniden sorulur.
        if episode == nil { searches[series.id] = nil }
        return episode
    }

    /// Yavaş hesabın önünde 5 saniyeden çok beklenmez.
    private static func find(_ series: MediaItem, model: AppModel) async -> Episode? {
        await withTaskGroup(of: Episode?.self) { group in
            group.addTask { try? await model.seriesDetails(series).seasons.first?.episodes.first }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }
}
