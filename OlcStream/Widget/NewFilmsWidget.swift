import AppIntents
import StreamCore
import SwiftUI
import UIKit
import WidgetKit

/// Ekleme listesindeki sıra: önce film, dizi ve kanallar, sonra hava, en sonda maçlar.
@main
struct OlcStreamWidgets: WidgetBundle {
    init() {
        // Çeviriler uygulamanın içinde durur: Uygulama.app/PlugIns/Widget.appex
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        AppLanguage.use(.system, folder: app)
    }

    var body: some Widget {
        // Ekleme listesinde de bu sırayla durur: film ve dizi, hava, radyo, takvim ve kısayollar, maç, en sonda ayarsızlar.
        AccountFilmsWidget()
        AccountSeriesWidget()
        ContinueWidget()
        WhatToWatchWidget()
        NewFilmsWidget()
        ChannelsWidget()
        WeatherWidgets().body
        MoreWeatherWidgets().body
        LockScreenWidgets().body
        PlainWidgets().body
    }
}

/// Herkese açık kaynaklardan yeni filmler, hesap gerekmez.
struct NewFilmsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "yeniFilmler", intent: FilmChoice.self, provider: FilmProvider()) { entry in
            FilmsView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName(tr("Yeni çıkan filmler"))
        .description(tr("Yapımcıların ücretsiz yayınladığı Türk filmleri veya yeni çıkan yabancı filmler."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

enum FilmOrigin: String, AppEnum {
    case turkish
    case foreign

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Filmler"
    static let caseDisplayRepresentations: [FilmOrigin: DisplayRepresentation] = [
        .turkish: "Türk filmleri (ücretsiz)",
        .foreign: "Yabancı filmler",
    ]
}

/// Widget'a uzun basınca "Widget'ı Düzenle" ile açılan seçim.
struct FilmChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Filmler"

    @Parameter(title: "Göster", default: .turkish)
    var origin: FilmOrigin
}

/// Widget'taki geri ve ileri düğmeleri: önceki veya sıradaki yapımlar hemen gelir.
struct ShowNextTitles: AppIntent {
    static let title: LocalizedStringResource = "Sıradaki"
    static let isDiscoverable = false

    @Parameter(title: "Widget")
    var kind: String

    init() {}

    @Parameter(title: "Adım", default: 1)
    var step: Int

    init(kind: String, step: Int) {
        self.kind = kind
        self.step = step
    }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(Self.skipped(in: kind) + step, forKey: Self.key(kind))
        return .result()
    }

    static func skipped(in kind: String) -> Int { UserDefaults.standard.integer(forKey: key(kind)) }
    private static func key(_ kind: String) -> String { "atlanan-\(kind)" }
}

struct FilmEntry: TimelineEntry {
    let date: Date
    var kind = "yeniFilmler"
    var title = tr("Yeni çıkan filmler")
    /// Yapımcıların resimleri yatay, afişler dikeydir.
    var isWide = false
    var films: [WidgetFeed.Title] = []
    var emptyText = tr("İnternet yok")

    func count(in family: WidgetFamily) -> Int {
        switch family {
        case .systemSmall, .accessoryRectangular, .accessoryInline: 1
        case .systemLarge: isWide ? 6 : 8
        default: isWide ? 2 : 4
        }
    }

    /// Seçilen sürede bir sıradaki yapımlar görünür. iPhone widget'a az bellek ve günde sınırlı yenileme verir,
    /// daha çok resim konunca widget hiç değişmeyebilir.
    func timeline(of all: [WidgetFeed.Title], in family: WidgetFamily, every interval: Double = 120) -> Timeline<FilmEntry> {
        guard !all.isEmpty else { return Timeline(entries: [self], policy: .after(.now.addingTimeInterval(30 * 60))) }
        let count = count(in: family)
        let pages = max(1, all.count / count)
        let turn = Int(Date.now.timeIntervalSince1970 / interval)
        let first = turn + ShowNextTitles.skipped(in: kind)
        // Geri düğmesiyle eksiye düşse de sayfa numarası eksi olmaz.
        func page(_ step: Int) -> Int { ((first + step) % pages + pages) % pages }
        let entries = (0..<20).map { step in
            var entry = self
            entry.films = Array(all.dropFirst(page(step) * count).prefix(count))
            // Kilit ekranında resim görünmez, widget'ın belleğini doldurmasın.
            if family == .accessoryRectangular || family == .accessoryInline { entry.films = entry.films.map(\.withoutPicture) }
            return step == 0
                ? entry : entry.moved(to: Date(timeIntervalSince1970: Double(turn + step) * interval))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func moved(to date: Date) -> FilmEntry {
        FilmEntry(date: date, kind: kind, title: title, isWide: isWide, films: films, emptyText: emptyText)
    }
}

struct FilmProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FilmEntry { FilmEntry(date: .now) }

    func snapshot(for choice: FilmChoice, in context: Context) async -> FilmEntry {
        var entry = FilmEntry(date: .now, isWide: choice.origin == .turkish)
        entry.films = await Self.films(choice.origin, limit: entry.count(in: context.family))
        return entry
    }

    func timeline(for choice: FilmChoice, in context: Context) async -> Timeline<FilmEntry> {
        let entry = FilmEntry(date: .now, isWide: choice.origin == .turkish)
        return entry.timeline(of: await Self.films(choice.origin, limit: 24), in: context.family)
    }

    private static func films(_ origin: FilmOrigin, limit: Int) async -> [WidgetFeed.Title] {
        // Yavaş ağda resimlerin hepsi beklenmez, o ana kadar gelenler gösterilir.
        let end = Date.now.addingTimeInterval(12)
        let found = Array(await (origin == .turkish ? turkishFilms() : foreignFilms()).prefix(limit))
        var films: [WidgetFeed.Title] = []
        for start in stride(from: 0, to: found.count, by: 4) where films.isEmpty || Date.now < end {
            films += await withTaskGroup(of: (Int, WidgetFeed.Title).self) { group in
                for (index, (film, picture)) in found[start..<min(start + 4, found.count)].enumerated() {
                    group.addTask {
                        var film = film
                        if let picture { film.picture = await WidgetPicture.load(picture, timeout: 4) }
                        return (index, film)
                    }
                }
                var loaded: [(Int, WidgetFeed.Title)] = []
                for await one in group { loaded.append(one) }
                return loaded.sorted { $0.0 < $1.0 }.map { $0.1 }
            }
        }
        return films
    }

    private static func turkishFilms() async -> [(WidgetFeed.Title, URL?)] {
        let feed = FilmFeed(http: WidgetFetcher())
        let found = await withTaskGroup(of: [FilmFeed.Film].self) { group in
            for channel in FilmFeed.producers {
                group.addTask { (try? await feed.films(ofChannel: channel)) ?? [] }
            }
            var found: [FilmFeed.Film] = []
            for await films in group { found += films }
            return found
        }
        return found.sorted { $0.published > $1.published }.map {
            (
                WidgetFeed.Title(id: $0.id, name: $0.title, source: nil, link: FilmFeed.link(to: $0)),
                URL(string: "https://i.ytimg.com/vi/\($0.id)/mqdefault.jpg")
            )
        }
    }

    private static func foreignFilms() async -> [(WidgetFeed.Title, URL?)] {
        let year = Calendar(identifier: .gregorian).component(.year, from: .now)
        let shelf = TitleShelf.all(hasTMDBKey: false, year: year)
            .first { $0.kind == .movie && $0.content == .new(year: year) }
        guard let shelf else { return [] }
        let titles = try? await TitleCatalog(http: WidgetFetcher(), tmdbKey: "").titles(of: shelf)
        return (titles ?? []).compactMap { title in
            guard let poster = title.posterURL else { return nil }
            let link = TitleLink(id: title.id, kind: title.kind).url
            return (WidgetFeed.Title(id: title.id, name: title.name, source: nil, link: link), poster)
        }
    }
}

struct WidgetFetcher: HTTPFetching {
    func data(for request: HTTPRequest) async throws -> Data {
        // Yanıt vermeyen sunucu bir dakika beklenirse iPhone widget'ı kapatır.
        var call = URLRequest(url: request.url, timeoutInterval: 10)
        for (name, value) in request.headers { call.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await URLSession.shared.data(for: call)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw SourceError.unexpectedResponse
        }
        return data
    }
}

extension WidgetFeed.Title {
    fileprivate var withoutPicture: Self {
        var title = self
        title.picture = nil
        return title
    }
}

struct FilmsView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FilmEntry

    var body: some View {
        if family == .accessoryInline {
            Label(entry.films.first?.name ?? entry.title, systemImage: "film").widgetURL(entry.films.first?.link)
        } else if family == .accessoryRectangular {
            VStack(alignment: .leading) {
                Label(entry.title, systemImage: "film").font(.caption2).foregroundStyle(.secondary).minimumScaleFactor(0.7)
                Text(entry.films.first?.name ?? entry.emptyText).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                if let source = entry.films.first?.source { Text(source).font(.caption) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(entry.films.first?.link)
        } else if entry.films.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "film").font(.title2)
                Text(entry.title).font(.caption.weight(.semibold))
                Text(entry.emptyText).font(.caption2)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
        } else if family == .systemSmall, let film = entry.films.first {
            VStack(alignment: .leading, spacing: 6) {
                // Düğmeler resmin üstündedir, filmin adına bütün genişlik kalır.
                Poster(film: film).overlay(alignment: .bottomTrailing) {
                    stepButtons.background(.black.opacity(0.55), in: .capsule).padding(4)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(film.name).font(.caption.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    if let source = film.source { Text(source).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            .widgetURL(film.link)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(entry.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    stepButtons
                }
                ForEach(rows, id: \.first?.id) { row in
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(row) { film in
                            if let url = film.link { Link(destination: url) { card(film) } } else { card(film) }
                        }
                    }
                }
            }
        }
    }

    private var stepButtons: some View {
        HStack(spacing: family == .systemSmall ? 2 : 14) {
            stepButton(tr("Önceki"), symbol: "backward.fill", step: -1)
            stepButton(tr("Sıradaki"), symbol: "forward.fill", step: 1)
        }
    }

    private func stepButton(_ title: String, symbol: String, step: Int) -> some View {
        Button(intent: ShowNextTitles(kind: entry.kind, step: step)) {
            Image(systemName: symbol).font(.caption).padding(.horizontal, 6).padding(.vertical, 8).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(family == .systemSmall ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
        .accessibilityLabel(title)
    }

    private var rows: [[WidgetFeed.Title]] {
        let columns = entry.isWide ? 2 : 4
        return stride(from: 0, to: entry.films.count, by: columns).map {
            Array(entry.films[$0..<min($0 + columns, entry.films.count)])
        }
    }

    private func card(_ film: WidgetFeed.Title) -> some View {
        VStack(spacing: 2) {
            Poster(film: film)
            Text(film.name).font(.caption2).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
            if let source = film.source { Text(source).font(.system(size: 9)).foregroundStyle(.secondary).minimumScaleFactor(0.7) }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }
}

private struct Poster: View {
    let film: WidgetFeed.Title

    var body: some View {
        Color.clear
            .overlay {
                if let image = film.picture.flatMap(UIImage.init(data:)) {
                    // Afiş kırpılmadan görünür, kenarda kalan boşluğu kendi bulanık hali doldurur.
                    Image(uiImage: image).resizable().scaledToFill().blur(radius: 14).overlay(.black.opacity(0.25))
                } else {
                    Rectangle().fill(.fill.secondary).overlay { Image(systemName: "film").foregroundStyle(.secondary) }
                }
            }
            .overlay {
                if let image = film.picture.flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFit() }
            }
            .overlay(alignment: .bottom) {
                if let progress = film.progress { ProgressView(value: min(max(progress, 0), 1)).padding(4) }
            }
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityLabel(film.name)
    }
}
