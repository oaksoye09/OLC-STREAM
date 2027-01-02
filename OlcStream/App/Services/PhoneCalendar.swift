import EventKit
import StreamCore
import SwiftUI
import WidgetKit

/// iPhone'daki bütün takvimler. Kayıtlar yalnızca ekranda gösterilir, hiçbir yere gönderilmez.
@MainActor
@Observable
final class PhoneCalendar {
    struct Entry: Identifiable {
        let id: String
        let title: String
        let calendar: String
        let color: Color
        /// Bütün gün süren kayıtta boştur.
        let time: String?
    }

    struct Episode {
        let title: String
        let day: DateComponents
    }

    static let addsEpisodesKey = "takvimeBolumEkle"
    private static let calendarKey = "takvimKimligi"
    private static let calendarName = "Olc Stream"

    private(set) var status = EKEventStore.authorizationStatus(for: .event)
    private(set) var entries: [String: [Entry]] = [:]

    @ObservationIgnored private var store = EKEventStore()

    var isAllowed: Bool { status == .fullAccess }
    var canAsk: Bool { status == .notDetermined || status == .writeOnly }

    func ask() async {
        await Self.requestAccess()
        // İzinden önce açılan depo takvimleri görmeyebilir.
        store = EKEventStore()
        refreshStatus()
        WidgetCenter.shared.reloadTimelines(ofKind: "takvim")
    }

    func refreshStatus() { status = EKEventStore.authorizationStatus(for: .event) }

    private nonisolated static func requestAccess() async {
        _ = try? await EKEventStore().requestFullAccessToEvents()
    }

    /// Verilen aralığın kayıtları, güne göre. Uygulamanın eklediği bölümler sayfada zaten vardır.
    func load(_ interval: DateInterval, calendar: Calendar, key: (Date) -> String) {
        guard isAllowed else {
            entries = [:]
            return
        }
        let own = UserDefaults.standard.string(forKey: Self.calendarKey)
        var found: [String: [Entry]] = [:]
        let events = store.events(matching: store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil))
            .filter { $0.calendar?.calendarIdentifier != own }
            .sorted { first, second in
                if first.isAllDay != second.isAllDay { return first.isAllDay }
                return (first.startDate ?? .distantPast) < (second.startDate ?? .distantPast)
            }
        for (index, event) in events.enumerated() {
            guard let start = event.startDate, let end = event.endDate else { continue }
            let color: CGColor? = event.calendar?.cgColor
            var day = calendar.startOfDay(for: max(start, interval.start))
            repeat {
                let isFirstDay = calendar.isDate(day, inSameDayAs: start)
                let entry = Entry(
                    id: "\(index)", title: event.title ?? tr("Adsız"), calendar: event.calendar?.title ?? "",
                    color: color.map { Color(cgColor: $0) } ?? .gray,
                    time: event.isAllDay || !isFirstDay ? nil : start.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale)))
                found[key(day), default: []].append(entry)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            } while day < min(end, interval.end)
        }
        entries = found
    }

    struct MatchEntry: Identifiable {
        let id: String
        let title: String
        let start: Date
        let isAllDay: Bool
        let calendar: String
    }

    /// Takvimlerdeki maçlar, önümüzdeki iki ay.
    /// Takvim yavaş yanıt verebilir, ekran donmasın diye arka planda okunur.
    func matches(teams: [SportsTeam]) async -> [MatchEntry] {
        guard isAllowed else { return [] }
        return await Task.detached(priority: .userInitiated) { Self.readMatches(teams: teams) }.value
    }

    private nonisolated static func readMatches(teams: [SportsTeam]) -> [MatchEntry] {
        guard let end = Calendar.current.date(byAdding: .month, value: 2, to: .now) else { return [] }
        let store = EKEventStore()
        let events = store.events(matching: store.predicateForEvents(withStart: .now, end: end, calendars: nil))
        var found: [MatchEntry] = []
        for event in events {
            guard let start = event.startDate, let title = event.title else { continue }
            let calendar = event.calendar?.title ?? ""
            guard SportsMatch.isMatch(title: title, calendar: calendar, teams: teams) else { continue }
            found.append(MatchEntry(id: "\(found.count)", title: title, start: start, isAllDay: event.isAllDay, calendar: calendar))
        }
        return found.sorted { $0.start < $1.start }
    }

    /// Bölümleri uygulamanın kendi takvimine yazar, öteki takvimlere dokunmaz.
    /// `isComplete` değilse eksik kalan dizilerin kayıtları silinmez.
    func write(_ episodes: [Episode], isComplete: Bool, calendar: Calendar) throws {
        guard isAllowed else { return }
        let target = try ownCalendar()
        let today = calendar.startOfDay(for: .now)
        guard let end = calendar.date(byAdding: .year, value: 2, to: today) else { return }
        var missing: [String: (Episode, Date)] = [:]
        for episode in episodes {
            guard let date = calendar.date(from: episode.day), date >= today, date < end else { continue }
            missing["\(episode.title)|\(date.timeIntervalSince1970)"] = (episode, date)
        }
        for event in store.events(matching: store.predicateForEvents(withStart: today, end: end, calendars: [target])) {
            let isKnown = missing.removeValue(
                forKey: "\(event.title ?? "")|\(calendar.startOfDay(for: event.startDate).timeIntervalSince1970)") != nil
            if !isKnown, isComplete { try store.remove(event, span: .thisEvent, commit: false) }
        }
        for (episode, date) in missing.values {
            let event = EKEvent(eventStore: store)
            event.calendar = target
            event.title = episode.title
            event.startDate = date
            event.endDate = date
            event.isAllDay = true
            event.availability = .free
            try store.save(event, span: .thisEvent, commit: false)
        }
        try store.commit()
    }

    /// Yalnızca uygulamanın açtığı takvimi siler.
    func removeOwnCalendar() throws {
        guard isAllowed, let id = UserDefaults.standard.string(forKey: Self.calendarKey) else { return }
        if let own = store.calendar(withIdentifier: id), own.title == Self.calendarName {
            try store.removeCalendar(own, commit: true)
        }
        UserDefaults.standard.removeObject(forKey: Self.calendarKey)
    }

    private func ownCalendar() throws -> EKCalendar {
        if let id = UserDefaults.standard.string(forKey: Self.calendarKey), let own = store.calendar(withIdentifier: id) {
            return own
        }
        // Google ve Exchange hesapları uygulamaların takvim açmasına izin vermeyebilir.
        let sources = [store.defaultCalendarForNewEvents?.source].compactMap { $0 }
            + store.sources.filter { $0.sourceType == .local || $0.sourceType == .calDAV }
        var failure: any Error = CocoaError(.featureUnsupported)
        for source in sources {
            let own = EKCalendar(for: .event, eventStore: store)
            own.title = Self.calendarName
            own.cgColor = UIColor.systemPurple.cgColor
            own.source = source
            do {
                try store.saveCalendar(own, commit: true)
                UserDefaults.standard.set(own.calendarIdentifier, forKey: Self.calendarKey)
                return own
            } catch {
                failure = error
            }
        }
        throw failure
    }
}
