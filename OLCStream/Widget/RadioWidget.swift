import AppIntents
import StreamCore
import SwiftUI
import UIKit
import WidgetKit

/// Seçilen radyoyu uygulamayı açmadan çalar ve durdurur.
struct RadioWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "radyo", intent: RadioChoice.self, provider: RadioProvider()) { entry in
            RadioWidgetView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName("Radyo")
        .description("Uygulamayı açmadan radyo çalar. Radyoyu değiştirmek için widget'a uzun bas.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Widget'a uzun basınca "Widget'ı Düzenle" ile açılan seçim.
struct RadioChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Radyo"

    @Parameter(title: "Radyo")
    var station: StationEntity?
}

struct StationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Radyo"
    static let defaultQuery = StationQuery()

    /// Radyonun bütün bilgisi, böylece seçim internetsiz de okunur.
    let id: String
    let name: String
    let country: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(country)")
    }

    init?(_ station: RadioStation) {
        guard let code = station.code else { return nil }
        id = code
        name = station.name
        country = Locale(identifier: "tr").localizedString(forRegionCode: station.country) ?? station.country
    }
}

struct StationQuery: EntityStringQuery {
    private var directory: RadioDirectory { RadioDirectory(http: WidgetFetcher()) }

    func entities(for ids: [String]) async throws -> [StationEntity] {
        ids.compactMap { RadioStation(code: $0).flatMap(StationEntity.init) }
    }

    func entities(matching text: String) async throws -> [StationEntity] {
        try await directory.stations(named: text).prefix(50).compactMap(StationEntity.init)
    }

    /// Türkiye'de ve dünyada çok dinlenenler. Kalanı aramayla bulunur.
    func suggestedEntities() async throws -> [StationEntity] {
        async let turkish = directory.stations(in: "TR")
        async let world = directory.worldwide(perCountry: 2)
        let stations = try await turkish.prefix(40) + world.filter { $0.country != "TR" }.prefix(40)
        return stations.compactMap(StationEntity.init)
    }
}

/// Uygulamada o an çalan veya en son dinlenen radyo ve şarkısı.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "simdiCalan", provider: NowPlayingProvider()) { entry in
            RadioWidgetView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName("Şimdi çalan")
        .description("Radyoda çalan şarkı ve şarkıcı. Buradan durdurup yeniden çalabilirsin.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct RadioEntry: TimelineEntry {
    let date: Date
    var station: RadioStation?
    var song: String?
    var artist: String?
    var isOn = false
    var picture: Data?
    var emptyText = "Radyo listesi alınamadı"

    init(date: Date = .now, station: RadioStation? = nil) {
        self.date = date
        self.station = station
    }

    init(_ playing: WidgetFeed.Playing) {
        date = .now
        station = playing.station
        song = playing.song
        artist = playing.artist
        isOn = playing.isOn
        picture = playing.picture
    }
}

private struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> RadioEntry { RadioEntry() }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (RadioEntry) -> Void) {
        Task { completion(await Self.entry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<RadioEntry>) -> Void) {
        // Şarkı değişince uygulama haber verir. Uygulama kapanırsa çeyrek saatte "durdu" görünür.
        Task { completion(Timeline(entries: [await Self.entry()], policy: .after(.now.addingTimeInterval(15 * 60)))) }
    }

    private static func entry() async -> RadioEntry {
        if let playing = await WidgetFeed.current().playing { return RadioEntry(playing) }
        var entry = RadioEntry()
        entry.emptyText = "Uygulamada bir radyo aç"
        return entry
    }
}

private struct RadioProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> RadioEntry { RadioEntry() }

    func snapshot(for choice: RadioChoice, in context: Context) async -> RadioEntry { await entry(for: choice) }

    func timeline(for choice: RadioChoice, in context: Context) async -> Timeline<RadioEntry> {
        Timeline(entries: [await entry(for: choice)], policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    /// Radyo seçilmediyse Türkiye'de en çok dinlenen.
    private func entry(for choice: RadioChoice) async -> RadioEntry {
        var station = choice.station.flatMap { RadioStation(code: $0.id) }
        if station == nil { station = try? await RadioDirectory(http: WidgetFetcher()).stations(in: "TR").first }
        if let playing = await WidgetFeed.current().playing, playing.isOn, playing.station.id == station?.id {
            return RadioEntry(playing)
        }
        var entry = RadioEntry(station: station)
        if let logo = station?.logo { entry.picture = await WidgetPicture.load(logo, width: 160) }
        return entry
    }
}

private struct RadioWidgetView: View {
    let entry: RadioEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(entry.song ?? entry.station?.name ?? "Radyo", systemImage: "radio")
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text(entry.song ?? entry.station?.name ?? "Radyo").font(.headline)
                if let artist = entry.artist { Text(artist) }
                if entry.song != nil, let station = entry.station { Text(station.name).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(URL(string: "olcstream://sayfa/radyo"))
        default: card
        }
    }

    @ViewBuilder
    private var card: some View {
        if let station = entry.station {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    picture
                    Spacer(minLength: 0)
                    Button(intent: ToggleRadio(station: station)) {
                        Image(systemName: entry.isOn ? "pause.fill" : "play.fill").font(.title3).frame(width: 44, height: 44)
                            .background(.tint.opacity(0.2), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .accessibilityLabel(entry.isOn ? "Durdur" : "Çal")
                }
                Spacer(minLength: 0)
                if let song = entry.song, !song.isEmpty {
                    Text(song).font(.headline).lineLimit(1)
                    if let artist = entry.artist, !artist.isEmpty { Text(artist).font(.subheadline).lineLimit(1) }
                    Text(station.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text(station.name).font(.headline).lineLimit(2)
                    Text(entry.isOn ? "Çalıyor" : "Radyo").font(.caption).foregroundStyle(.secondary)
                }
            }
            .widgetURL(URL(string: "olcstream://sayfa/radyo"))
        } else {
            Label(entry.emptyText, systemImage: "radio").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var pictureSize: CGFloat { family == .systemLarge ? 190 : 52 }

    @ViewBuilder
    private var picture: some View {
        if let image = entry.picture.flatMap(UIImage.init(data:)) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: pictureSize, height: pictureSize).clipShape(.rect(cornerRadius: 10))
        } else {
            Image(systemName: "radio").font(.title).foregroundStyle(.tint).frame(width: pictureSize, height: pictureSize)
        }
    }
}
