import StreamCore
import SwiftUI

/// Hesapta en son güncellenen dizilerin son bölümleri.
struct NewEpisodesShelf: View {
    private struct Entry: Identifiable {
        var id: String { series.id }
        let series: MediaItem
        let episode: Episode
    }

    @Environment(AppModel.self) private var model
    let series: [MediaItem]
    @State private var entries: [Entry] = []

    var body: some View {
        Group {
            if entries.isEmpty {
                // `task` bağlanacak bir görünüm ister.
                Color.clear.frame(height: 0)
            } else {
                Shelf(title: tr("Yeni eklenen bölümler")) {
                    ForEach(entries) { entry in
                        NavigationLink(value: entry.series) {
                            VStack(alignment: .leading, spacing: 4) {
                                Color.clear
                                    .aspectRatio(2 / 3, contentMode: .fit)
                                    .overlay { Artwork(item: entry.series) }
                                    .cardShape()
                                Text(entry.series.shownName).font(.subheadline).lineLimit(1).padding(.top, 4)
                                Text(entry.episode.mark.text).font(.caption).foregroundStyle(.secondary)
                            }
                            .posterWidth()
                        }
                        .buttonStyle(.card)
                    }
                }
            }
        }
        .task(id: series.map(\.id)) { await load() }
    }

    private func load() async {
        var found: [String: Episode] = [:]
        // Sunucuyu yormamak için üçer üçer sorulur.
        for start in stride(from: 0, to: series.count, by: 3) {
            await withTaskGroup(of: (String, Episode?).self) { group in
                for item in series[start..<min(start + 3, series.count)] {
                    group.addTask {
                        let details = try? await model.seriesDetails(item)
                        return (item.id, details?.seasons.max { $0.number < $1.number }?.episodes.last)
                    }
                }
                for await (id, episode) in group { found[id] = episode }
            }
            guard !Task.isCancelled else { return }
        }
        entries = series.compactMap { item in found[item.id].map { Entry(series: item, episode: $0) } }
    }
}
