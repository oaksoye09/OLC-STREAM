import AppIntents
import StreamCore
import SwiftUI
import WidgetKit

/// Uygulamada seçilen favori takımın sıradaki maçı ve son sonucu. Maçları widget kendisi sorar.
struct TeamWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "mac", intent: TeamChoice.self, provider: TeamProvider()) { entry in
            TeamWidgetView(entry: entry)
                .widgetURL(URL(string: "olcstream://sayfa/spor"))
                .containerBackground(for: .widget) { TeamWidgetView.background(entry) }
        }
        .configurationDisplayName(tr("Favori takım"))
        .description(tr("Takımının sıradaki maçı ve son sonucu. Birden fazla takımın varsa seçmek için widget'a uzun bas."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct TeamEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Takım"
    static let defaultQuery = TeamQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct TeamQuery: EntityQuery {
    func entities(for ids: [String]) async throws -> [TeamEntity] { try await suggestedEntities().filter { ids.contains($0.id) } }

    func suggestedEntities() async throws -> [TeamEntity] {
        (await WidgetFeed.current().teams ?? []).map { TeamEntity(id: $0.id, name: $0.name) }
    }
}

struct TeamChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Favori takım"

    @Parameter(title: "Takım")
    var team: TeamEntity?
}

struct TeamEntry: TimelineEntry {
    let date: Date
    var team: SportsTeam?
    var next: SportsMatch?
    var last: SportsMatch?
    /// Amblemler, takım numarasına göre.
    var badges: [String: UIImage] = [:]
    var emptyText = tr("Uygulamada Spor radarından favori takımını seç")
}

struct TeamProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TeamEntry { TeamEntry(date: .now) }

    func snapshot(for choice: TeamChoice, in context: Context) async -> TeamEntry { await entry(for: choice) }

    func timeline(for choice: TeamChoice, in context: Context) async -> Timeline<TeamEntry> {
        let entry = await entry(for: choice)
        var entries = [entry]
        // Maç başlayınca "Oynanıyor" yazar.
        if let start = entry.next?.start, start > .now {
            entries.append(TeamEntry(date: start, team: entry.team, next: entry.next, last: entry.last, badges: entry.badges))
        }
        var refresh = Date.now.addingTimeInterval(3 * 60 * 60)
        if let start = entry.next?.start {
            // Biten maçın sonucu beklenmeden gelsin.
            let finish = start.addingTimeInterval(2 * 60 * 60)
            if finish > .now { refresh = min(refresh, finish) } else { refresh = .now.addingTimeInterval(20 * 60) }
        }
        return Timeline(entries: entries, policy: .after(refresh))
    }

    private func entry(for choice: TeamChoice) async -> TeamEntry {
        await inTime(or: TeamEntry(date: .now, emptyText: tr("Maçlar alınamadı"))) { await load(choice) }
    }

    private func load(_ choice: TeamChoice) async -> TeamEntry {
        var entry = TeamEntry(date: .now)
        let teams = await WidgetFeed.current().teams ?? []
        guard let team = teams.first(where: { $0.id == choice.team?.id }) ?? teams.first else { return entry }
        entry.team = team
        guard let matches = try? await SportsDirectory(http: WidgetFetcher()).nextAndLast(of: team.id) else {
            entry.emptyText = tr("Maçlar alınamadı")
            return entry
        }
        entry.emptyText = tr("Yakında maç yok")
        entry.next = matches.first { [.waiting, .playing].contains($0.state()) }
        entry.last = matches.last { $0.state() == .finished }
        for side in [entry.next?.home, entry.next?.away, entry.last?.home, entry.last?.away].compactMap({ $0 }) where entry.badges[side.id] == nil {
            guard let badge = side.badge, let url = URL(string: badge.absoluteString + "/small"),
                let data = try? await WidgetFetcher().data(for: HTTPRequest(url: url))
            else { continue }
            entry.badges[side.id] = UIImage(data: data)
        }
        return entry
    }
}

private struct TeamWidgetView: View {
    let entry: TeamEntry
    @Environment(\.widgetFamily) private var family

    private static var turkish: Locale { AppLanguage.locale }

    static func background(_ entry: TeamEntry) -> some View {
        LinearGradient(colors: [color(of: entry.team), Color(red: 0.08, green: 0.13, blue: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private static func color(of team: SportsTeam?) -> Color {
        guard let text = team?.color, text.hasPrefix("#"), let code = Int(text.dropFirst(), radix: 16) else {
            return Color(red: 0.13, green: 0.42, blue: 0.26)
        }
        let red = Double((code >> 16) & 0xFF) / 255
        let green = Double((code >> 8) & 0xFF) / 255
        let blue = Double(code & 0xFF) / 255
        return Color(red: red * 0.75, green: green * 0.75, blue: blue * 0.75)
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(entry.next.map { "\(when($0)) \($0.title)" } ?? tr("Yakında maç yok"), systemImage: "sportscourt")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let match = entry.next ?? entry.last {
                    Label(when(match), systemImage: "sportscourt").font(.caption.weight(.semibold))
                    names(match).font(.headline)
                } else {
                    Text(entry.emptyText).font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(spacing: 12) {
                if let next = entry.next { card(next, title: tr("Sıradaki maç")) }
                if let last = entry.last { card(last, title: tr("Son sonuç")) }
                if entry.next == nil, entry.last == nil { empty }
            }
            .foregroundStyle(.white)
        default:
            Group {
                if let match = entry.next ?? entry.last {
                    card(match, title: entry.next == nil ? tr("Son sonuç") : tr("Sıradaki maç"))
                } else {
                    empty
                }
            }
            .foregroundStyle(.white)
        }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "sportscourt.fill").font(.title2)
            Text(entry.emptyText).font(.caption).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func card(_ match: SportsMatch, title: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption2.weight(.semibold)).opacity(0.8)
            HStack(spacing: 6) {
                badge(match.home)
                Text(match.state(at: entry.date) == .waiting ? "–" : match.score ?? "–").font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                badge(match.away)
            }
            names(match, alignment: .center).font(.caption.weight(.semibold))
            Text(when(match)).font(.caption2).opacity(0.9)
        }
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Takımlar alt altadır, uzun adlar küçülerek sığar.
    private func names(_ match: SportsMatch, alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            if match.hasSides {
                Text(match.home.name).lineLimit(1)
                Text(match.away.name).lineLimit(1)
            } else {
                Text(match.title).lineLimit(2).multilineTextAlignment(alignment == .center ? .center : .leading)
            }
        }
        .minimumScaleFactor(0.55)
    }

    @ViewBuilder private func badge(_ side: SportsMatch.Side) -> some View {
        Group {
            if let picture = entry.badges[side.id] {
                Image(uiImage: picture).resizable().scaledToFit()
            } else {
                Image(systemName: "shield.lefthalf.filled").resizable().scaledToFit().padding(4).opacity(0.7)
            }
        }
        .frame(width: family == .systemSmall ? 32 : 40, height: family == .systemSmall ? 32 : 40)
        .accessibilityHidden(true)
    }

    private func when(_ match: SportsMatch) -> String {
        switch match.state(at: entry.date) {
        case .playing: return tr("Oynanıyor")
        case .postponed: return tr("Ertelendi")
        case .waiting, .finished: break
        }
        let clock = match.start.formatted(Date.FormatStyle(locale: Self.turkish).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        let calendar = Calendar.current
        let day: String
        if calendar.isDate(match.start, inSameDayAs: entry.date) {
            day = tr("Bugün")
        } else {
            day = match.start.formatted(Date.FormatStyle(locale: Self.turkish).day().month(.abbreviated).weekday(.abbreviated))
        }
        return match.state(at: entry.date) == .finished ? day : "\(day) \(clock)"
    }
}
