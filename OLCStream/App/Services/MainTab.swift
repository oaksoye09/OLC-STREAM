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
    case weather = "hava"

    static let storageKey = "sekmeler"
    /// iPhone'un kendi çubuğu daha fazlasını "Daha Fazla" sekmesine koyar.
    static let systemLimit = 5
    static let limit = 7
    static let standard: [MainTab] = [.home, .live, .movie, .series, .radio, .cameras, .weather]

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
        case .home, .radio, .cameras, .discover, .weather: nil
        }
    }

    var title: String {
        switch self {
        case .home: "Ana sayfa"
        case .radio: "Radyo"
        case .cameras: "Kamera"
        case .discover: "Keşfet"
        case .weather: "Hava"
        case .live, .movie, .series: kind?.title ?? ""
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .radio: "radio"
        case .cameras: "video"
        case .discover: "sparkles.tv"
        case .weather: "cloud.sun"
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

    /// Sırasını daha önce kendi seçenlere yeni sekme bir kez eklenir, yer yoksa eklenmez.
    static func addWeatherOnce() {
        let defaults = UserDefaults.standard
        let key = "havaSekmesiEklendi"
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        guard let saved = defaults.string(forKey: storageKey), !saved.isEmpty else { return }
        let tabs = tabs(from: saved)
        if !tabs.contains(.weather), tabs.count < limit { defaults.set(save(tabs + [.weather]), forKey: storageKey) }
    }

    static func save(_ tabs: [MainTab]) -> String { tabs.map(\.rawValue).joined(separator: ",") }
}
