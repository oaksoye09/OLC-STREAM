import AppIntents
import StreamCore
import SwiftUI
import UIKit
import WidgetKit

@main
struct OlcPlayerWidgets: WidgetBundle {
    var body: some Widget {
        NewFilmsWidget()
        ShortcutsWidget()
    }
}

/// Yeni filmler. Widget uygulamanın hesaplarına erişemez, listeler herkese açık kaynaklardan gelir.
struct NewFilmsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "yeniFilmler", intent: FilmChoice.self, provider: FilmProvider()) { entry in
            FilmsView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName("Yeni filmler")
        .description("Yapımcıların ücretsiz yayınladığı Türk filmleri veya yeni çıkan yabancı filmler.")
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

struct FilmEntry: TimelineEntry {
    struct Film: Identifiable, Sendable {
        let id: String
        let name: String
        let pictureURL: URL?
        let link: URL?
        var picture: Data?
    }

    let date: Date
    var origin = FilmOrigin.turkish
    let films: [Film]
}

struct FilmProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FilmEntry {
        FilmEntry(date: .now, films: [])
    }

    func snapshot(for choice: FilmChoice, in context: Context) async -> FilmEntry {
        let count = Self.count(for: context.family, choice.origin)
        let films = await Self.films(choice.origin).prefix(count).withPictures()
        return FilmEntry(date: .now, origin: choice.origin, films: films)
    }

    func timeline(for choice: FilmChoice, in context: Context) async -> Timeline<FilmEntry> {
        let count = Self.count(for: context.family, choice.origin)
        let all = await Self.films(choice.origin)
        // Üç saatte bir sıradaki filmler görünür, altı saat sonra liste yenilenir.
        var entries: [FilmEntry] = []
        for step in 0..<2 {
            let films = await all.dropFirst(step * count).prefix(count).withPictures()
            guard !films.isEmpty else { continue }
            let date = Date.now.addingTimeInterval(Double(step) * 3 * 60 * 60)
            entries.append(FilmEntry(date: date, origin: choice.origin, films: films))
        }
        guard !entries.isEmpty else {
            // İnternet yoksa yarım saat sonra yeniden denenir.
            let entry = FilmEntry(date: .now, origin: choice.origin, films: [])
            return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60)))
        }
        return Timeline(entries: entries, policy: .after(.now.addingTimeInterval(6 * 60 * 60)))
    }

    /// Yapımcıların resimleri yatay, yabancı film afişleri dikeydir.
    private static func count(for family: WidgetFamily, _ origin: FilmOrigin) -> Int {
        switch family {
        case .systemSmall: 1
        case .systemLarge: origin == .turkish ? 6 : 8
        default: origin == .turkish ? 2 : 4
        }
    }

    private static func films(_ origin: FilmOrigin) async -> [FilmEntry.Film] {
        origin == .turkish ? await turkishFilms() : await foreignFilms()
    }

    private static func turkishFilms() async -> [FilmEntry.Film] {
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
            FilmEntry.Film(
                id: $0.id, name: $0.title, pictureURL: URL(string: "https://i.ytimg.com/vi/\($0.id)/mqdefault.jpg"),
                link: FilmFeed.link(to: $0))
        }
    }

    private static func foreignFilms() async -> [FilmEntry.Film] {
        let year = Calendar(identifier: .gregorian).component(.year, from: .now)
        let shelf = TitleShelf.all(hasTMDBKey: false, year: year)
            .first { $0.kind == .movie && $0.content == .new(year: year) }
        guard let shelf else { return [] }
        let titles = try? await TitleCatalog(http: WidgetFetcher(), tmdbKey: "").titles(of: shelf)
        return (titles ?? []).compactMap { title in
            guard let poster = title.posterURL else { return nil }
            return FilmEntry.Film(
                id: title.id, name: title.name, pictureURL: poster, link: TitleLink(id: title.id, kind: title.kind).url)
        }
    }
}

private struct WidgetFetcher: HTTPFetching {
    func data(for request: HTTPRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: request.url)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw SourceError.unexpectedResponse
        }
        return data
    }
}

extension Collection where Element == FilmEntry.Film, Self: Sendable {
    /// Resimler widget'ın küçük bellek sınırına sığsın diye küçültülür.
    fileprivate func withPictures() async -> [FilmEntry.Film] {
        var films: [FilmEntry.Film] = []
        for var film in self {
            if let url = film.pictureURL, let (data, _) = try? await URLSession.shared.data(from: url),
                let image = UIImage(data: data), image.size.width > 0
            {
                let scale = Swift.min(1, 320 / image.size.width)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                film.picture = await image.byPreparingThumbnail(ofSize: size)?.jpegData(compressionQuality: 0.8)
            }
            films.append(film)
        }
        return films
    }
}

private struct FilmsView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FilmEntry

    var body: some View {
        if entry.films.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "film").font(.title2)
                Text("Yeni filmler").font(.caption)
            }
            .foregroundStyle(.secondary)
        } else if family == .systemSmall, let film = entry.films.first {
            VStack(alignment: .leading, spacing: 6) {
                Poster(film: film)
                Text(film.name).font(.caption.weight(.semibold)).lineLimit(1)
            }
            .widgetURL(film.link)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Yeni filmler").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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

    private var rows: [[FilmEntry.Film]] {
        let columns = entry.origin == .turkish ? 2 : 4
        return stride(from: 0, to: entry.films.count, by: columns).map {
            Array(entry.films[$0..<min($0 + columns, entry.films.count)])
        }
    }

    private func card(_ film: FilmEntry.Film) -> some View {
        VStack(spacing: 4) {
            Poster(film: film)
            Text(film.name).font(.caption2).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct Poster: View {
    let film: FilmEntry.Film

    var body: some View {
        Color.clear
            .overlay {
                if let image = film.picture.flatMap(UIImage.init(data:)) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Rectangle().fill(.fill.secondary)
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityLabel(film.name)
    }
}
