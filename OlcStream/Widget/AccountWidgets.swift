import StreamCore
import SwiftUI
import WidgetKit

/// Bütün hesapların son eklenen filmleri, karışık.
struct AccountFilmsWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.editable(kind: "sonFilmler", title: tr("Son eklenen filmler")) { $0.movies }
            .description(tr("Bütün IPTV'lerine son eklenen filmler, karışık. Türü ve değişme süresini seçmek için widget'a uzun bas."))
    }
}

struct AccountSeriesWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.editable(kind: "sonDiziler", title: tr("Son eklenen diziler")) { $0.series }
            .description(tr("Bütün IPTV'lerine son eklenen diziler, karışık. Türü ve değişme süresini seçmek için widget'a uzun bas."))
    }
}

struct ContinueWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "devamEt", title: tr("İzlemeye devam et")) { $0.watching }
            .description(tr("Yarım kalan film ve dizilerin."))
    }
}

/// Favori ve son izlenen kanallar.
struct ChannelsWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "kanallarim", title: tr("Kanallarım")) { $0.channels ?? [] }
            .description(tr("Favori ve son izlediğin canlı kanallar. Dokununca kanal açılır."))
    }
}

/// Hesaplardaki filmlerden ve dizilerden rastgele öneriler.
struct WhatToWatchWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.editable(kind: "neIzlemeli", title: tr("Ne izlemeli?")) { $0.picks ?? [] }
            .description(tr("IPTV'lerinden rastgele film ve dizi önerileri. Türü ve değişme süresini seçmek için widget'a uzun bas."))
    }
}

/// Ayarsız olanlar, nedeni PlainWidgets.swift'te yazar.
struct PlainFilmsWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "sonFilmlerAyarsiz", title: tr("Son eklenen filmler"), name: tr("Son eklenen filmler (ayarsız)")) { $0.movies }
            .description(tr("Öteki widget'lar gri kalıyorsa bunu kullan."))
    }
}

struct PlainSeriesWidget: Widget {
    var body: some WidgetConfiguration {
        AccountTitles.configuration(kind: "sonDizilerAyarsiz", title: tr("Son eklenen diziler"), name: tr("Son eklenen diziler (ayarsız)")) { $0.series }
            .description(tr("Öteki widget'lar gri kalıyorsa bunu kullan."))
    }
}

private enum AccountTitles {
    @MainActor
    static func configuration(
        kind: String, title: String, name: String? = nil, titles: @escaping @Sendable (WidgetFeed) -> [WidgetFeed.Title]
    ) -> some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AccountProvider(kind: kind, title: title, titles: titles)) { entry in
            FilmsView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName(name ?? title)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

extension AccountTitles {
    /// "Widget'ı Düzenle" ile türü, sırası ve süresi seçilenler.
    @MainActor
    static func editable(
        kind: String, title: String, titles: @escaping @Sendable (WidgetFeed) -> [WidgetFeed.Title]
    ) -> some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind, intent: TitleChoice.self, provider: EditableProvider(kind: kind, title: title, titles: titles)
        ) { entry in
            FilmsView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName(title)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

private struct EditableProvider: AppIntentTimelineProvider {
    let kind: String
    let title: String
    let titles: @Sendable (WidgetFeed) -> [WidgetFeed.Title]

    func placeholder(in context: Context) -> FilmEntry { FilmEntry(date: .now, kind: kind, title: title) }

    func snapshot(for choice: TitleChoice, in context: Context) async -> FilmEntry {
        var (entry, films) = await content(for: choice)
        entry.films = Array(films.prefix(entry.count(in: context.family)))
        return entry
    }

    func timeline(for choice: TitleChoice, in context: Context) async -> Timeline<FilmEntry> {
        let (entry, films) = await content(for: choice)
        return entry.timeline(of: films, in: context.family, every: choice.pace.seconds)
    }

    private func content(for choice: TitleChoice) async -> (FilmEntry, [WidgetFeed.Title]) {
        let feed = await WidgetFeed.current()
        var entry = FilmEntry(date: .now, kind: kind, title: title, emptyText: tr("Uygulamayı bir kez aç"))
        var films = titles(feed)
        if let genre = choice.genre?.id {
            entry.title = "\(title) · \(genre)"
            films = feed.genres?[TitleChoice.key(kind: kind, genre: genre)] ?? []
        }
        return (entry, choice.order == .shuffled ? films.shuffledForToday() : films)
    }
}

private struct AccountProvider: TimelineProvider {
    let kind: String
    let title: String
    let titles: @Sendable (WidgetFeed) -> [WidgetFeed.Title]

    private var empty: FilmEntry { FilmEntry(date: .now, kind: kind, title: title, emptyText: tr("Uygulamayı bir kez aç")) }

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
    private static var radioFile: URL { URL.cachesDirectory.appending(path: "calan-radyo.json") }

    /// Yalnızca çalan radyo. Film afişleri okunmaz: widget'ın belleği azdır, dolunca iPhone onu kapatır ve eski radyo kalır.
    static func playing() async -> Playing? {
        if let url = URL(string: "http://127.0.0.1:\(port)\(radioPath)") {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
            for attempt in 0..<2 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(500)) }
                guard let answer = try? await URLSession.shared.data(for: request).0,
                    let feed = try? JSONDecoder().decode(WidgetFeed.self, from: answer)
                else { continue }
                guard let playing = feed.playing else { break }
                try? JSONEncoder().encode(playing).write(to: radioFile, options: .atomic)
                return playing
            }
        }
        return stopped((try? Data(contentsOf: radioFile)).flatMap { try? JSONDecoder().decode(Playing.self, from: $0) })
    }

    private static var file: URL { URL.cachesDirectory.appending(path: "uygulamadan.json") }

    /// Uygulama çalışıyorsa ondan, çalışmıyorsa son alınandan.
    static func current() async -> WidgetFeed {
        if let url = URL(string: "http://127.0.0.1:\(port)/") {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
            var answer = try? await URLSession.shared.data(for: request).0
            if answer == nil {
                // Uygulama bağlantısını o an yeniliyor olabilir, durmuş sayılmadan önce bir kez daha sorulur.
                try? await Task.sleep(for: .milliseconds(700))
                answer = try? await URLSession.shared.data(for: request).0
            }
            if let answer, let feed = try? JSONDecoder().decode(WidgetFeed.self, from: answer) {
                // Uygulama yeni açıldıysa listeler henüz gelmemiştir, eskiler kalır.
                var kept = saved
                if !feed.movies.isEmpty { kept.movies = feed.movies }
                if !feed.series.isEmpty { kept.series = feed.series }
                if !feed.movies.isEmpty || !feed.series.isEmpty || !feed.watching.isEmpty { kept.watching = feed.watching }
                if let picks = feed.picks, !picks.isEmpty { kept.picks = picks }
                if let channels = feed.channels { kept.channels = channels }
                if let teams = feed.teams { kept.teams = teams }
                if let genres = feed.genres { kept.genres = (kept.genres ?? [:]).merging(genres.filter { !$0.value.isEmpty }) { $1 } }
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

extension [WidgetFeed.Title] {
    /// Karışık ama gün boyu aynı sıra: geri düğmesi gerçekten bir öncekini getirir.
    fileprivate func shuffledForToday() -> Self {
        var state = UInt64(Date.now.timeIntervalSince1970 / 86400)
        var mixed = self
        for index in mixed.indices.reversed() {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            mixed.swapAt(index, Int((state >> 33) % UInt64(index + 1)))
        }
        return mixed
    }
}
