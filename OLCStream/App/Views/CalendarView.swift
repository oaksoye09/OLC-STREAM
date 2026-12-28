import StreamCore
import SwiftUI

/// Favori ve izlenen dizilerin yeni bölümlerinin yayın günleri.
struct CalendarView: View {
    private struct Airing: Identifiable {
        var id: String { "\(series.id)-\(episode.season)-\(episode.number)" }
        let series: MediaItem
        let episode: EpisodeDate
    }

    @Environment(AppModel.self) private var model
    @State private var airings: [String: [Airing]]?
    @State private var month = Date.now
    @State private var selected = Self.key(.now)

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "tr_TR")
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    var body: some View {
        List {
            Section { monthGrid }
            Section(dayTitle) {
                if let airings {
                    let today = airings[selected] ?? []
                    if today.isEmpty { Text("Bu gün yeni bölüm yok.").foregroundStyle(.secondary) }
                    ForEach(today) { airing in
                        NavigationLink(value: airing.series) {
                            VStack(alignment: .leading) {
                                Text(airing.series.name)
                                Text([airingMark(airing), airing.episode.name].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            if model.followedSeries.isEmpty {
                Text("Takvim, favorilere eklediğin ve izlediğin dizilerden oluşur.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Takvim")
        .navigationBarTitleDisplayMode(.inline)
        .task { if airings == nil { await load() } }
    }

    private func airingMark(_ airing: Airing) -> String {
        WatchProgress.EpisodeMark(season: airing.episode.season, number: airing.episode.number).text
    }

    private var dayTitle: String {
        guard let date = try? Date(selected, strategy: .iso8601.year().month().day()) else { return selected }
        // Tarih UTC gece yarısıdır, aynı saat diliminde yazılmazsa gün kayabilir.
        var style = Date.FormatStyle(date: .complete, time: .omitted, locale: Locale(identifier: "tr_TR"))
        style.timeZone = .gmt
        return date.formatted(style)
    }

    private var monthGrid: some View {
        VStack(spacing: 14) {
            HStack {
                Button("Önceki ay", systemImage: "chevron.left") { move(-1) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "tr_TR")))).font(.headline)
                Spacer()
                Button("Sonraki ay", systemImage: "chevron.right") { move(1) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            // Liste satırındaki LazyVGrid'in yüksekliği durmadan değişip uygulamayı kapatıyordu.
            Grid(horizontalSpacing: 4, verticalSpacing: 8) {
                GridRow {
                    ForEach(["Pt", "Sa", "Ça", "Pe", "Cu", "Ct", "Pz"], id: \.self) {
                        Text($0).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                }
                let days = days
                ForEach(0..<6, id: \.self) { week in
                    GridRow {
                        ForEach(0..<7, id: \.self) { weekday in
                            let index = week * 7 + weekday
                            if index < days.count, let date = days[index] {
                                day(date)
                            } else {
                                Color.clear.frame(height: 40)
                            }
                        }
                    }
                }
            }
        }
    }

    private func day(_ date: Date) -> some View {
        let key = Self.key(date)
        let hasEpisode = airings?[key] != nil
        return Button {
            selected = key
        } label: {
            VStack(spacing: 3) {
                Text(Self.calendar.component(.day, from: date), format: .number)
                    .fontWeight(Self.calendar.isDateInToday(date) ? .bold : .regular)
                Circle().fill(hasEpisode ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear)).frame(width: 6, height: 6)
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(selected == key ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityValue(hasEpisode ? "Yeni bölüm var" : "")
    }

    /// Ayın günleri, başında haftanın boş günleriyle.
    private var days: [Date?] {
        let calendar = Self.calendar
        guard let interval = calendar.dateInterval(of: .month, for: month),
            let range = calendar.range(of: .day, in: .month, for: month)
        else { return [] }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading)
            + range.map { calendar.date(byAdding: .day, value: $0 - 1, to: interval.start) }
    }

    private func move(_ months: Int) {
        month = Self.calendar.date(byAdding: .month, value: months, to: month) ?? month
    }

    private func load() async {
        var found: [String: [Airing]] = [:]
        for series in model.followedSeries.prefix(40) {
            guard let info = await model.info(for: series),
                let episodes = try? await model.titles.guide.episodeDates(of: info.id)
            else { continue }
            for episode in episodes { found[episode.day, default: []].append(Airing(series: series, episode: episode)) }
        }
        if !Task.isCancelled { airings = found }
    }
}
