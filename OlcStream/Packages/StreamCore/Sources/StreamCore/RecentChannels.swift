import Foundation

/// Son izlenen kanalların kendiliğinden silinmesi. Süre her kanalın son izlendiği andan başlar.
public enum RecentChannels {
    /// Kendiliğinden silinmez.
    public static let off = 0
    public static let hourChoices = [off, 1, 3, 6, 12, 24, 48]
    public static let defaultHours = 48

    /// Süresi dolmamış kanalların izlenme anları. Anı bilinmeyen eski kayıtlar şimdi izlenmiş sayılır.
    public static func remaining(_ ids: [String], watchedAt dates: [String: Date], hours: Int, now: Date = .now) -> [String: Date] {
        var kept: [String: Date] = [:]
        for id in ids {
            // Telefonun saati geri alındıysa gelecekte kalan tarih kanalı sonsuza kadar tutmasın.
            let date = min(dates[id] ?? now, now)
            if hours == off || now.timeIntervalSince(date) < Double(hours) * 3600 { kept[id] = date }
        }
        return kept
    }
}
