import AppIntents
import SwiftUI
import WidgetKit

/// Bir widget paketi en çok on widget alır, sonrakiler buradadır.
struct LockScreenWidgets: WidgetBundle {
    var body: some Widget {
        WhatToWatchWidget()
        ChannelsWidget()
        AiringWidget()
        ShortcutButtonWidget()
        RadarWidget()
    }
}

/// "Takip ettiklerim"e yazılan takımın maçı veya program. Dokununca kanal açılır.
struct AiringWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "mac", provider: AiringProvider()) { entry in
            AiringView(entry: entry).containerBackground(Color(.secondarySystemBackground), for: .widget)
        }
        .configurationDisplayName("Maç ve program")
        .description("Takip ettiğin takımın maçı veya programın saati. Dokununca kanal açılır.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .systemSmall, .systemMedium])
    }
}

private struct AiringEntry: TimelineEntry {
    let date: Date
    /// Süren yayın başta, sonra sıradakiler.
    var airings: [WidgetFeed.Airing] = []
}

private struct AiringProvider: TimelineProvider {
    func placeholder(in context: Context) -> AiringEntry { AiringEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (AiringEntry) -> Void) {
        Task { completion(Self.entry(at: .now, of: await WidgetFeed.current().airings ?? [])) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<AiringEntry>) -> Void) {
        Task {
            let airings = await WidgetFeed.current().airings ?? []
            // Yayın başlayınca "Şimdi" yazar, bitince sıradaki gelir.
            let changes = airings.flatMap { [$0.start, $0.end] }.filter { $0 > .now }.sorted().prefix(20)
            let entries = ([.now] + changes).map { Self.entry(at: $0, of: airings) }
            completion(Timeline(entries: entries, policy: .after(.now.addingTimeInterval(60 * 60))))
        }
    }

    private static func entry(at date: Date, of airings: [WidgetFeed.Airing]) -> AiringEntry {
        AiringEntry(date: date, airings: Array(airings.filter { $0.end > date }.prefix(3)))
    }
}

private struct AiringView: View {
    let entry: AiringEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let airing = entry.airings.first {
            Group {
                switch family {
                case .accessoryInline: Label("\(time(of: airing)) \(airing.title)", systemImage: "sportscourt")
                case .systemMedium: list
                default: card(airing)
                }
            }
            .widgetURL(airing.link)
        } else {
            Group {
                if family == .accessoryInline {
                    Label("Yakında maç yok", systemImage: "sportscourt")
                } else {
                    Label("Yakında yayın yok. Takım eklemek için dokun", systemImage: "sportscourt").font(.caption)
                }
            }
            .widgetURL(URL(string: "olcstream://sayfa/takip"))
        }
    }

    private func card(_ airing: WidgetFeed.Airing) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(time(of: airing), systemImage: airing.start <= entry.date ? "play.circle.fill" : "clock").font(.caption.weight(.semibold))
            Text(airing.title).font(.headline).lineLimit(family == .systemSmall ? 4 : 1)
            Text(airing.channel).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(entry.airings) { airing in
                if let link = airing.link { Link(destination: link) { row(airing) } } else { row(airing) }
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ airing: WidgetFeed.Airing) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(airing.title).font(.subheadline.weight(.semibold))
            Text("\(time(of: airing)) · \(airing.channel)").font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func time(of airing: WidgetFeed.Airing) -> String {
        if airing.start <= entry.date { return "Şimdi" }
        let clock = airing.start.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDate(airing.start, inSameDayAs: entry.date) { return clock }
        return "\(airing.start.formatted(.dateTime.weekday(.abbreviated))) \(clock)"
    }
}

/// Kilit ekranında uygulamanın bir bölümünü açan yuvarlak düğme.
struct ShortcutButtonWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "kisayolDugmesi", intent: ShortcutChoice.self, provider: ShortcutButtonProvider()) { entry in
            ShortcutButtonView(page: entry.page).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Bölüm aç")
        .description("Filmler, diziler, radyo, kameralar... Eklemeden sonra dokunup bölümü seç.")
        .supportedFamilies([.accessoryCircular])
    }
}

/// Değerler uygulamadaki `HomeScreenAction` ile aynıdır.
enum ShortcutPage: String, AppEnum {
    case live = "canli"
    case movies = "filmler"
    case series = "diziler"
    case radio = "radyo"
    case cameras = "kameralar"
    case newest = "yeniEklenenler"
    case suggestions = "neIzlesem"
    case continueWatching = "devamEt"
    case calendar = "takvim"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bölüm"
    static let caseDisplayRepresentations: [ShortcutPage: DisplayRepresentation] = [
        .live: "Canlı TV", .movies: "Filmler", .series: "Diziler", .radio: "Radyo", .cameras: "Kameralar",
        .newest: "Yeni eklenenler", .suggestions: "Ne izlesem?", .continueWatching: "Devam et", .calendar: "Takvim",
    ]

    /// Yuvarlağa sığan kısa ad ve simge.
    var label: (name: String, symbol: String) {
        switch self {
        case .live: ("Canlı", "tv")
        case .movies: ("Film", "film")
        case .series: ("Dizi", "rectangle.stack")
        case .radio: ("Radyo", "radio")
        case .cameras: ("Kamera", "video")
        case .newest: ("Yeni", "sparkles")
        case .suggestions: ("Öneri", "sparkles.tv")
        case .continueWatching: ("Devam", "play.circle")
        case .calendar: ("Takvim", "calendar")
        }
    }
}

struct ShortcutChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Bölüm aç"

    @Parameter(title: "Bölüm", default: .movies)
    var page: ShortcutPage
}

private struct ShortcutButtonEntry: TimelineEntry {
    let date: Date
    let page: ShortcutPage
}

private struct ShortcutButtonProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ShortcutButtonEntry { ShortcutButtonEntry(date: .now, page: .movies) }

    func snapshot(for choice: ShortcutChoice, in context: Context) async -> ShortcutButtonEntry {
        ShortcutButtonEntry(date: .now, page: choice.page)
    }

    func timeline(for choice: ShortcutChoice, in context: Context) async -> Timeline<ShortcutButtonEntry> {
        Timeline(entries: [ShortcutButtonEntry(date: .now, page: choice.page)], policy: .never)
    }
}

private struct ShortcutButtonView: View {
    let page: ShortcutPage

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: page.label.symbol).font(.title3)
                Text(page.label.name).font(.system(size: 10, weight: .medium)).minimumScaleFactor(0.7).lineLimit(1)
            }
            .padding(4)
        }
        .widgetURL(URL(string: "olcstream://sayfa/\(page.rawValue)"))
    }
}
