import StreamCore
import SwiftUI
import WidgetKit

/// Bütün hesapların son eklenen filmleri, karışık.
struct AccountFilmsWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "sonFilmler", title: "Son eklenen filmler") { $0.movies }
            .description("Bütün IPTV'lerine son eklenen filmler, karışık. Birkaç dakikada bir değişir, dokununca açılır.")
    }
}

struct AccountSeriesWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "sonDiziler", title: "Son eklenen diziler") { $0.series }
            .description("Bütün IPTV'lerine son eklenen diziler, karışık. Birkaç dakikada bir değişir, dokununca açılır.")
    }
}

struct ContinueWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "devamEt", title: "İzlemeye devam et") { $0.watching }
            .description("Yarım kalan film ve dizilerin.")
    }
}

/// Hesaplardaki filmlerden ve dizilerden rastgele öneriler.
struct WhatToWatchWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "neIzlemeli", title: "Ne izlemeli?") { $0.picks ?? [] }
            .description("IPTV'lerinden rastgele film ve dizi önerileri. Birkaç dakikada bir değişir, dokununca açılır.")
    }
}

private enum AccountTitles {
    @MainActor
    static func configuration(
        kind: String, title: String, titles: @escaping @Sendable (WidgetFeed) -> [WidgetFeed.Title]
    ) -> some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AccountProvider(kind: kind, title: title, titles: titles)) { entry in
            FilmsView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName(title)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

private struct AccountProvider: TimelineProvider {
    let kind: String
    let title: String
    let titles: @Sendable (WidgetFeed) -> [WidgetFeed.Title]

    private var empty: FilmEntry { FilmEntry(date: .now, kind: kind, title: title, emptyText: "Uygulamayı bir kez aç") }

    func placeholder(in context: Context) -> FilmEntry { empty }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (FilmEntry) -> Void) {
        let family = context.family
        Task {
            var entry = empty
            entry.films = Array(titles(await WidgetFeed.current()).prefix(entry.count(in: family)))
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<FilmEntry>) -> Void) {
        let family = context.family
        Task { completion(empty.timeline(of: titles(await WidgetFeed.current()), in: family)) }
    }
}

extension WidgetFeed {
    private static var file: URL { URL.cachesDirectory.appending(path: "uygulamadan.json") }

    /// Uygulama çalışıyorsa ondan, çalışmıyorsa son alınandan.
    static func current() async -> WidgetFeed {
        if let url = URL(string: "http://127.0.0.1:\(port)/") {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
            if let (data, _) = try? await URLSession.shared.data(for: request),
                let feed = try? JSONDecoder().decode(WidgetFeed.self, from: data)
            {
                // Uygulama yeni açıldıysa listeler henüz gelmemiştir, eskiler kalır.
                var kept = saved
                if !feed.movies.isEmpty { kept.movies = feed.movies }
                if !feed.series.isEmpty { kept.series = feed.series }
                if !feed.movies.isEmpty || !feed.series.isEmpty || !feed.watching.isEmpty { kept.watching = feed.watching }
                if let picks = feed.picks, !picks.isEmpty { kept.picks = picks }
                if let airings = feed.airings { kept.airings = airings }
                kept.playing = feed.playing ?? stopped(kept.playing)
                try? JSONEncoder().encode(kept).write(to: file, options: .atomic)
                return kept
            }
        }
        var feed = saved
        feed.playing = stopped(feed.playing)
        return feed
    }

    private static var saved: WidgetFeed {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(WidgetFeed.self, from: $0) } ?? WidgetFeed()
    }

    /// Uygulama çalışmıyorsa radyo da çalmıyordur.
    private static func stopped(_ playing: Playing?) -> Playing? {
        playing.map { Playing(station: $0.station, song: nil, artist: nil, isOn: false, picture: $0.picture) }
    }
}
