import Foundation

/// Neyin ne kadar izlendiği. Yalnızca telefonda durur.
public struct WatchStats: Codable, Equatable, Sendable {
    public struct Title: Codable, Equatable, Identifiable, Sendable {
        public var id: String { "\(kind.rawValue)-\(name)" }
        public let kind: MediaKind
        public let name: String
        public internal(set) var seconds: Double
    }

    struct Day: Codable, Equatable, Sendable {
        /// Tür adına göre saniye.
        var kinds: [String: Double] = [:]
        /// Günün 24 saati.
        var hours = [Double](repeating: 0, count: 24)
        var titles: [Title] = []
    }

    /// Anahtar "2026-12-28" biçimindedir.
    private var days: [String: Day] = [:]

    public init() {}

    public mutating func add(
        _ seconds: Double, kind: MediaKind, name: String, at date: Date = .now, calendar: Calendar = .current
    ) {
        guard seconds > 0 else { return }
        let key = Self.key(date, calendar)
        var day = days[key] ?? Day()
        day.kinds[kind.rawValue, default: 0] += seconds
        day.hours[calendar.component(.hour, from: date)] += seconds
        if let index = day.titles.firstIndex(where: { $0.kind == kind && $0.name == name }) {
            day.titles[index].seconds += seconds
        } else {
            day.titles.append(Title(kind: kind, name: name, seconds: seconds))
        }
        days[key] = day
    }

    public struct Month: Equatable, Sendable {
        public struct Day: Equatable, Identifiable, Sendable {
            public var id: Date { date }
            public let date: Date
            public let seconds: Double
        }

        /// Ayın bugüne kadarki bütün günleri, izlenmeyenler sıfırdır.
        public let days: [Day]
        public let kinds: [MediaKind: Double]
        public let hours: [Double]
        /// En çok izlenen başta.
        public let titles: [Title]

        public var total: Double { kinds.values.reduce(0, +) }
        public var watchedDays: Int { days.count { $0.seconds > 0 } }
        /// Yalnızca izlenen günlerin ortalaması.
        public var average: Double { watchedDays > 0 ? total / Double(watchedDays) : 0 }
        /// Art arda izlenen en çok gün.
        public var longestStreak: Int {
            var (best, current) = (0, 0)
            for day in days {
                current = day.seconds > 0 ? current + 1 : 0
                best = max(best, current)
            }
            return best
        }
    }

    /// `date` tarihinin ayı.
    public func month(of date: Date, now: Date = .now, calendar: Calendar = .current) -> Month {
        guard let range = calendar.dateInterval(of: .month, for: date) else {
            return Month(days: [], kinds: [:], hours: [Double](repeating: 0, count: 24), titles: [])
        }
        var (list, kinds) = ([Month.Day](), [MediaKind: Double]())
        var hours = [Double](repeating: 0, count: 24)
        var titles: [String: Title] = [:]
        var current = range.start
        while current < range.end, current <= now {
            let day = days[Self.key(current, calendar)]
            list.append(Month.Day(date: current, seconds: day?.kinds.values.reduce(0, +) ?? 0))
            for (name, seconds) in day?.kinds ?? [:] {
                if let kind = MediaKind(rawValue: name) { kinds[kind, default: 0] += seconds }
            }
            for (hour, seconds) in (day?.hours ?? []).enumerated() where hour < 24 { hours[hour] += seconds }
            for title in day?.titles ?? [] {
                if titles[title.id] == nil { titles[title.id] = title } else { titles[title.id]?.seconds += title.seconds }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        let sorted = titles.values.sorted { ($0.seconds, $1.name) > ($1.seconds, $0.name) }
        return Month(days: list, kinds: kinds, hours: hours, titles: sorted)
    }

    private static func key(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return [parts.year ?? 0, parts.month ?? 0, parts.day ?? 0].map { $0 < 10 ? "0\($0)" : "\($0)" }.joined(separator: "-")
    }
}
