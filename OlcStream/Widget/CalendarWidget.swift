import StreamCore
import EventKit
import SwiftUI
import WidgetKit

/// iPhone'daki bütün takvimlerin sıradaki kayıtları. İzin uygulamanın Takvim sayfasından verilir.
struct CalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "takvim", provider: CalendarProvider()) { entry in
            CalendarWidgetView(entry: entry)
                .containerBackground(Color(.secondarySystemBackground), for: .widget)
                .widgetURL(URL(string: "olcstream://sayfa/takvim"))
        }
        .configurationDisplayName(tr("Takvim"))
        .description(tr("Bugün ve sonraki günlerde takviminde ne varsa."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct CalendarEntry: TimelineEntry {
    struct Item: Identifiable {
        let id: Int
        let title: String
        let color: Color
        let start: Date
        let isAllDay: Bool
    }

    struct Day: Identifiable {
        var id: Date { date }
        let date: Date
        var items: [Item]
    }

    let date: Date
    var isAllowed = true
    /// Bugünden başlayarak kayıt olan günler.
    var days: [Day] = []
}

struct CalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry { CalendarEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) { completion(Self.entry()) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let halfHour = Date.now.addingTimeInterval(30 * 60)
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? halfHour
        completion(Timeline(entries: [Self.entry()], policy: .after(min(halfHour, midnight))))
    }

    private static func entry() -> CalendarEntry {
        var entry = CalendarEntry(date: .now)
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            entry.isAllowed = false
            return entry
        }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let end = calendar.date(byAdding: .day, value: 30, to: today) else { return entry }
        let store = EKEventStore()
        let events = store.events(matching: store.predicateForEvents(withStart: .now, end: end, calendars: nil))
        var days: [Date: [CalendarEntry.Item]] = [:]
        for (index, event) in events.enumerated() {
            guard let start = event.startDate else { continue }
            let color: CGColor? = event.calendar?.cgColor
            // Önceki günlerde başlayıp süren kayıt bugünün altında durur.
            days[max(today, calendar.startOfDay(for: start)), default: []].append(
                CalendarEntry.Item(
                    id: index, title: event.title ?? tr("Adsız"), color: color.map { Color(cgColor: $0) } ?? .gray,
                    start: start, isAllDay: event.isAllDay || start < today))
        }
        entry.days = days.sorted { $0.key < $1.key }.map { date, items in
            CalendarEntry.Day(
                date: date,
                items: items.sorted { $0.isAllDay == $1.isAllDay ? $0.start < $1.start : $0.isAllDay })
        }
        return entry
    }
}

private struct CalendarWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CalendarEntry

    private static var turkish: Locale { AppLanguage.locale }

    private var next: (day: CalendarEntry.Day, item: CalendarEntry.Item)? {
        guard let day = entry.days.first, let item = day.items.first else { return nil }
        return (day, item)
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(next.map { "\(time(of: $0.item, on: $0.day)) \($0.item.title)" } ?? (entry.isAllowed ? emptyText : tr("Takvim izni yok"))).privacySensitive()
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text(next?.item.title ?? tr("Takvim")).font(.headline)
                Text(next.map { time(of: $0.item, on: $0.day) } ?? emptyText).foregroundStyle(.secondary)
            }
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            .privacySensitive()
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                today
                list(rows: 4)
            }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 10) {
                today
                list(rows: 10)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                today
                list(rows: 2)
            }
        }
    }

    private var emptyText: String { entry.isAllowed ? tr("Yaklaşan kayıt yok") : tr("Uygulamada Takvim'den izin ver") }

    private var today: some View {
        // Küçük boyda kayıtlara yer kalsın diye gün ve sayı yan yanadır.
        let isSmall = family == .systemSmall
        let layout = isSmall ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        return layout {
            Text(entry.date, format: .dateTime.weekday(.wide).locale(Self.turkish)).font(.caption.weight(.semibold)).foregroundStyle(.tint)
            Text(entry.date, format: .dateTime.day()).font(.system(size: isSmall ? 24 : 34, weight: .semibold))
        }
        .lineLimit(1)
        .fixedSize()
    }

    @ViewBuilder
    private func list(rows: Int) -> some View {
        let shown = shownDays(rows: rows)
        VStack(alignment: .leading, spacing: 4) {
            if shown.isEmpty { Text(emptyText).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
            ForEach(shown) { day in
                // Küçük boyda yer yok, gün kaydın yanında yazar.
                if family != .systemSmall {
                    Text(name(of: day.date)).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                ForEach(day.items) { item in
                    HStack(spacing: 6) {
                        if family == .systemSmall {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.title).font(.caption).lineLimit(2).minimumScaleFactor(0.8)
                                Text(time(of: item, on: day)).font(.caption2).foregroundStyle(.secondary)
                            }
                        } else {
                            Text(item.title).font(.caption)
                            Spacer(minLength: 4)
                            if !item.isAllDay { Text(clock(item.start)).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                    .padding(.leading, 9)
                    .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(item.color).frame(width: 3) }
                }
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .privacySensitive()
    }

    /// Gün başlıkları da bir satır sayılır.
    private func shownDays(rows: Int) -> [CalendarEntry.Day] {
        let titleRows = family == .systemSmall ? 0 : 1
        var left = rows
        var shown: [CalendarEntry.Day] = []
        for var day in entry.days where left > titleRows {
            day.items = Array(day.items.prefix(left - titleRows))
            left -= day.items.count + titleRows
            shown.append(day)
        }
        return shown
    }

    private func name(of day: Date) -> String {
        if Calendar.current.isDate(day, inSameDayAs: entry.date) { return tr("Bugün") }
        return day.formatted(.dateTime.day().month(.wide).weekday(.wide).locale(Self.turkish))
    }

    private func time(of item: CalendarEntry.Item, on day: CalendarEntry.Day) -> String {
        let isToday = Calendar.current.isDate(day.date, inSameDayAs: entry.date)
        let name = isToday ? tr("Bugün") : day.date.formatted(.dateTime.day().month(.abbreviated).locale(Self.turkish))
        return item.isAllDay ? name : "\(name) \(clock(item.start))"
    }

    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
