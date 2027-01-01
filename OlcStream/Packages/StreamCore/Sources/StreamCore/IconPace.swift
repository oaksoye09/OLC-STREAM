import Foundation

/// Uygulama simgesinin kendiliğinden değişme sıklığı.
public enum IconPace {
    public static let hourChoices = [1, 2, 3, 4, 5, 6, 8, 12, 24, 48]

    /// Bir günden kısa sürelerde geçen saate, bir ve iki günde takvim gününe bakılır: simge her gün aynı saatte çıkmayı beklemez.
    public static func isDue(last: Date?, hours: Int, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let last, last <= now else { return true }
        guard hours >= 24 else { return now.timeIntervalSince(last) >= Double(hours) * 3600 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: now)).day ?? 0
        return days >= hours / 24
    }

    /// Listede sıradaki. Şimdiki listede yoksa baştan başlar.
    public static func next<Item: Equatable>(after current: Item, in items: [Item]) -> Item? {
        guard let index = items.firstIndex(of: current) else { return items.first }
        return items[(index + 1) % items.count]
    }
}
