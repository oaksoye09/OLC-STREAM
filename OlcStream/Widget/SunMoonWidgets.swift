import CoreLocation
import StreamCore
import SwiftUI
import WidgetKit

/// Gökyüzü hesabının yapılacağı yer. Hava sorulmaz, internet yalnızca yerin adı ve saati için gerekir.
struct SkySpot {
    var name: String?
    var isHere = false
    var spot: MoonSky.Spot?
    var timeZone = TimeZone.current
    var emptyText = ""

    static func find(_ place: WeatherPlace) async -> SkySpot {
        await inTime(15, or: SkySpot(isHere: place.isCurrent, emptyText: tr("Konum bulunamadı. Birazdan yeniden denenir"))) { await look(for: place) }
    }

    private static func look(for place: WeatherPlace) async -> SkySpot {
        var result = SkySpot(isHere: place.isCurrent)
        guard let location = await place.location() else {
            result.emptyText = await place.isCurrent ? WidgetLocation.missingText : tr("\(place.id) bulunamadı. Uzun bas, başka bir yer seç")
            return result
        }
        result.spot = MoonSky.Spot(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        if place.isCurrent {
            result.name = await WeatherWidgetProvider.district(at: location) ?? tr("Bulunduğun yer")
        } else {
            result.name = place.id
            result.timeZone = (try? await CLGeocoder().reverseGeocodeLocation(location))?.first?.timeZone ?? .current
        }
        return result
    }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = AppLanguage.locale
        calendar.firstWeekday = 2
        return calendar
    }

    var style: Date.FormatStyle { Date.FormatStyle(locale: AppLanguage.locale, timeZone: timeZone) }

    func clock(_ date: Date?) -> String {
        date.map { $0.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) } ?? "-"
    }

    func day(_ date: Date) -> DateInterval {
        calendar.dateInterval(of: .day, for: date) ?? DateInterval(start: date, duration: 86_400)
    }
}

struct SkySpotEntry: TimelineEntry {
    let date: Date
    var place = SkySpot()
}

struct SkySpotProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SkySpotEntry { SkySpotEntry(date: .now) }

    func snapshot(for choice: PlaceChoice, in context: Context) async -> SkySpotEntry {
        SkySpotEntry(date: .now, place: await SkySpot.find(choice.location ?? .current))
    }

    /// Güneş ve ay önceden hesaplanır, widget bir kez yüklenip saatlerce kendi kendine ilerler.
    func timeline(for choice: PlaceChoice, in context: Context) async -> Timeline<SkySpotEntry> {
        let place = await SkySpot.find(choice.location ?? .current)
        guard place.spot != nil else {
            return Timeline(entries: [SkySpotEntry(date: .now, place: place)], policy: .after(.now.addingTimeInterval(10 * 60)))
        }
        let entries = (0..<8).map { SkySpotEntry(date: .now.addingTimeInterval(Double($0) * 15 * 60), place: place) }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

// MARK: - Güneş

struct SunWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "gunes", intent: PlaceChoice.self, provider: SkySpotProvider()) { entry in
            SunWidgetView(entry: entry).widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName(tr("Gün doğumu ve gün batımı"))
        .description(tr("Güneşin gökteki yeri, sıradaki doğuşu ve batışı."))
        .supportedFamilies([.systemSmall])
    }
}

private struct SunWidgetView: View {
    let entry: SkySpotEntry

    private struct Event {
        let date: Date
        let isRise: Bool
        var title: String { isRise ? tr("Gün doğumu") : tr("Gün batımı") }
    }

    var body: some View {
        Group {
            if let spot = entry.place.spot {
                let events = events(spot)
                VStack(alignment: .leading, spacing: 2) {
                    if let next = events.first {
                        Label(next.title, systemImage: next.isRise ? "sunrise.fill" : "sunset.fill")
                            .font(.caption.weight(.semibold)).opacity(0.8)
                        Text(entry.place.clock(next.date)).font(.title.weight(.regular))
                        curve(spot).padding(.vertical, 4)
                        if events.count > 1 {
                            Text("\(events[1].title): \(entry.place.clock(events[1].date))").font(.caption2.weight(.semibold))
                        }
                    } else {
                        Text(tr("Bugün güneş doğmuyor veya batmıyor")).font(.footnote).lineLimit(4)
                        curve(spot)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                SkyEmpty(symbol: "sunrise", text: entry.place.emptyText).environment(\.colorScheme, .dark)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(red: 0.1, green: 0.16, blue: 0.36), Color(red: 0.36, green: 0.38, blue: 0.62)], startPoint: .top, endPoint: .bottom)
        }
    }

    /// Bugünün ve yarının olaylarından sıradakiler.
    private func events(_ spot: MoonSky.Spot) -> [Event] {
        let today = entry.place.day(entry.date)
        let tomorrow = entry.place.day(today.end.addingTimeInterval(3600))
        return [today, tomorrow].flatMap { day -> [Event] in
            let sun = MoonSky.sunCrossings(on: day, spot: spot)
            return [sun.rise.map { Event(date: $0, isRise: true) }, sun.set.map { Event(date: $0, isRise: false) }].compactMap { $0 }
        }
        .filter { $0.date > entry.date }
        .sorted { $0.date < $1.date }
    }

    /// Gün boyunca güneşin yolu. Çizgi ufuktur, altında kalan bölüm gecedir.
    private func curve(_ spot: MoonSky.Spot) -> some View {
        let day = entry.place.day(entry.date)
        let sun = MoonSky.sunCrossings(on: day, spot: spot)
        // Yol, öğleni tepe alan bir dalgadır. Ufuk doğuş ve batışın üstünden geçer.
        let noon = sun.rise.flatMap { rise in sun.set.map { rise.addingTimeInterval($0.timeIntervalSince(rise) / 2) } }
            ?? day.start.addingTimeInterval(12 * 3600)
        func height(_ date: Date) -> Double { cos(date.timeIntervalSince(noon) / 86_400 * 2 * .pi) }
        let horizon = height(sun.rise ?? day.start.addingTimeInterval(6 * 3600))
        return GeometryReader { space in
            let size = space.size
            let y = { (value: Double) -> CGFloat in 6 + (size.height - 12) * (1 - (value + 1) / 2) }
            let point = { (part: Double) -> CGPoint in
                CGPoint(x: size.width * part, y: y(height(day.start.addingTimeInterval(day.duration * part))))
            }
            let now = point(entry.date.timeIntervalSince(day.start) / day.duration)
            let isUp = now.y <= y(horizon)
            Path { path in
                path.move(to: point(0))
                for step in 1...48 { path.addLine(to: point(Double(step) / 48)) }
            }
            .stroke(.white.opacity(0.45), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            Path { path in
                path.move(to: CGPoint(x: 0, y: y(horizon)))
                path.addLine(to: CGPoint(x: size.width, y: y(horizon)))
            }
            .stroke(.white.opacity(0.7), lineWidth: 1)
            Circle().fill(isUp ? Color.yellow : .white.opacity(0.8)).frame(width: 11, height: 11)
                .shadow(color: isUp ? .yellow : .clear, radius: 5)
                .position(now)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Ay

struct MoonWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ay", intent: PlaceChoice.self, provider: SkySpotProvider()) { entry in
            MoonWidgetView(entry: entry)
                .containerBackground(.black, for: .widget)
                .environment(\.colorScheme, .dark)
                .widgetURL(URL(string: "olcstream://sayfa/hava"))
        }
        .configurationDisplayName(tr("Ay"))
        .description(tr("Ayın bu geceki görünüşü, doğuşu ve batışı. Büyük boyda iki haftalık ay takvimi."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct MoonWidgetView: View {
    let entry: SkySpotEntry
    @Environment(\.widgetFamily) private var family

    private var title: String { MoonPhase(at: entry.date).fullTitle }

    var body: some View {
        switch family {
        case .systemSmall:
            VStack(spacing: 6) {
                MoonPicture(date: entry.date, spot: entry.place.spot, side: 110)
                Text(title).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
        case .systemMedium:
            HStack(spacing: 16) {
                MoonPicture(date: entry.date, spot: entry.place.spot, side: 110)
                facts
            }
        default:
            VStack(spacing: 12) {
                HStack(spacing: 16) {
                    MoonPicture(date: entry.date, spot: entry.place.spot, side: 110).frame(maxHeight: 130)
                    facts
                }
                Divider()
                calendar
            }
        }
    }

    private var facts: some View {
        let day = entry.place.day(entry.date)
        let moon = entry.place.spot.map { MoonSky.moonCrossings(on: day, spot: $0) }
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            row(tr("Aydınlanma"), "%\(MoonPhase.light(at: entry.date))")
            row(tr("Ayın doğuşu"), entry.place.clock(moon?.rise))
            row(tr("Ayın batışı"), entry.place.clock(moon?.set))
            row(tr("Dolunay"), tr("\(MoonPhase.daysToFull(from: entry.date)) gün sonra"))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).fontWeight(.semibold)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    /// Bu hafta ve gelecek hafta.
    private var calendar: some View {
        let dates = entry.place.calendar
        let monday = dates.dateInterval(of: .weekOfYear, for: entry.date)?.start ?? entry.date
        let days = (0..<14).compactMap { dates.date(byAdding: .day, value: $0, to: monday) }
        return VStack(spacing: 8) {
            Text(entry.date.formatted(entry.place.style.month(.wide).year())).font(.footnote.weight(.semibold))
            HStack(spacing: 0) {
                ForEach(Array(AppLanguage.weekdayLetters.enumerated()), id: \.offset) { _, name in
                    Text(name).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            week(Array(days.prefix(7)))
            week(Array(days.dropFirst(7)))
        }
    }

    private func week(_ days: [Date]) -> some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = entry.place.calendar.isDate(day, inSameDayAs: entry.date)
                VStack(spacing: 4) {
                    MoonPicture(date: day.addingTimeInterval(21 * 3600), side: 28).frame(width: 28, height: 28)
                    Text("\(entry.place.calendar.component(.day, from: day))").font(.caption.weight(isToday ? .bold : .regular))
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background { if isToday { RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.2)) } }
            }
        }
    }
}
