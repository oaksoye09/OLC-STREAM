import Foundation
import Observation
import StreamCore

/// Çocuk modunda günde ne kadar izlenebileceği ve bugün ne kadarının kullanıldığı.
@MainActor
@Observable
final class ChildTime {
    static let limitKey = "cocukGunlukSure"
    private static let usedKey = "cocukKullanilan"
    private static let dayKey = "cocukGunu"
    static let shared = ChildTime()

    /// Dakika. Sıfırsa sınır yoktur.
    var limit: Int {
        didSet { UserDefaults.standard.set(limit, forKey: Self.limitKey) }
    }
    private(set) var used: Double
    private var day: String

    private init() {
        let defaults = UserDefaults.standard
        limit = defaults.integer(forKey: Self.limitKey)
        used = defaults.double(forKey: Self.usedKey)
        day = defaults.string(forKey: Self.dayKey) ?? ""
        startDay()
    }

    var isOver: Bool { limit > 0 && used >= Double(limit * 60) }

    func add(_ seconds: Double) {
        startDay()
        guard limit > 0 else { return }
        used += seconds
        UserDefaults.standard.set(used, forKey: Self.usedKey)
    }

    /// Yeni günde süre baştan başlar.
    func startDay() {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        let today = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        guard today != day else { return }
        day = today
        used = 0
        UserDefaults.standard.set(today, forKey: Self.dayKey)
        UserDefaults.standard.set(0, forKey: Self.usedKey)
    }

    static func name(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if minutes == 0 { return tr("Kapalı") }
        if hours == 0 { return tr("\(rest) dakika") }
        return rest == 0 ? tr("\(hours) saat") : tr("\(hours) saat \(rest) dakika")
    }
}
