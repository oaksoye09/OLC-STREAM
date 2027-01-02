import StreamCore
import SwiftUI

/// Alttaki çubuğun sekmeleri.
enum MainTab: String, CaseIterable, Identifiable, Codable {
    case home = "ana"
    case live = "canli"
    case movie = "film"
    case series = "dizi"
    case radio = "radyo"
    case cameras = "kamera"
    case discover = "kesfet"
    case sports = "spor"

    static let storageKey = "sekmeler"
    /// iPhone'un kendi çubuğu daha fazlasını "Daha Fazla" sekmesine koyar.
    static let systemLimit = 5
    static let limit = 8
    static let standard: [MainTab] = [.home, .live, .movie, .series, .radio, .cameras, .sports]

    var id: String { rawValue }

    init(_ kind: MediaKind) {
        switch kind {
        case .live: self = .live
        case .movie: self = .movie
        case .series: self = .series
        }
    }

    var kind: MediaKind? {
        switch self {
        case .live: .live
        case .movie: .movie
        case .series: .series
        case .home, .radio, .cameras, .discover, .sports: nil
        }
    }

    var title: String {
        switch self {
        case .home: tr("Ana sayfa")
        case .radio: tr("Radyo")
        case .cameras: tr("Kamera")
        case .discover: tr("Keşfet")
        case .sports: tr("Spor")
        case .live, .movie, .series: kind?.title ?? ""
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .radio: "radio"
        case .cameras: "video"
        case .discover: "sparkles.tv"
        case .sports: "sportscourt"
        case .live, .movie, .series: kind?.symbol ?? ""
        }
    }

    /// Kayıtlı sıra, "ana,canli" biçiminde. Ana sayfa her zaman vardır, Ayarlar oradan açılır.
    static func tabs(from saved: String) -> [MainTab] {
        var tabs: [MainTab] = []
        for tab in saved.split(separator: ",").compactMap({ MainTab(rawValue: String($0)) }) where !tabs.contains(tab) {
            tabs.append(tab)
        }
        if tabs.isEmpty { return standard }
        if !tabs.contains(.home) { tabs.insert(.home, at: 0) }
        if tabs.count > limit { tabs = [.home] + tabs.filter { $0 != .home }.prefix(limit - 1) }
        return tabs
    }

    /// Gizli bir sekme simge menüsünden veya widget'tan açılırsa o an için çubukta görünür.
    static func visible(from saved: String, selected: MainTab) -> [MainTab] {
        var tabs = tabs(from: saved)
        guard !tabs.contains(selected) else { return tabs }
        if tabs.count == limit, let last = tabs.lastIndex(where: { $0 != .home }) { tabs.remove(at: last) }
        return tabs + [selected]
    }

    /// Çubuğunu daha önce düzenleyenlere de Spor sekmesi bir kez, en sağa eklenir.
    static func addSportsOnce() {
        let key = "sporSekmesiEklendi"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        guard let saved = UserDefaults.standard.string(forKey: storageKey), !saved.isEmpty else { return }
        let tabs = tabs(from: saved)
        if !tabs.contains(.sports), tabs.count < limit { UserDefaults.standard.set(save(tabs + [.sports]), forKey: storageKey) }
    }

    static func save(_ tabs: [MainTab]) -> String { tabs.map(\.rawValue).joined(separator: ",") }
}
