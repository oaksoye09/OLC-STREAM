import Foundation
import StreamCore
import SwiftUI

/// Uygulamayı kullanan kişi. Her birinin favorileri ve izledikleri ayrıdır, hesaplar ve ayarlar ortaktır.
struct Profile: Codable, Identifiable, Hashable, Sendable {
    /// İlk profil, profiller gelmeden önceki favorileri ve izlenenleri taşır.
    static let mainID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    let id: UUID
    var name: String
    var emoji: String
    /// `colors` içindeki sıra.
    var color: Int

    static let colors: [UInt32] = [0x3B82F6, 0x8B5CF6, 0xEC4899, 0xEF4444, 0xF97316, 0xEAB308, 0x22C55E, 0x14B8A6]
    static let emojis = [
        "😀", "😎", "🤓", "🥳", "😇", "🤠", "👨", "👩", "👦", "👧", "👶", "👴", "👵", "🦁", "🐯", "🐼", "🦊", "🐱", "🐶", "🦄",
        "⚽️", "🏀", "🎮", "🎬", "🎧", "🚀", "🌟", "🌸", "🔥", "👑",
    ]

    var tint: Color { Color(uiColor: UIColor(rgb: Self.colors[min(max(color, 0), Self.colors.count - 1)])) }
}

@MainActor
@Observable
final class Profiles {
    static let shared = Profiles()
    static let asksKey = "profilSor"
    private static let listKey = "profiller"
    private static let activeKey = "acikProfil"

    private(set) var all: [Profile]
    private(set) var activeID: UUID
    /// "Açılışta profil sor" açıkken bu açılışta henüz seçilmedi.
    private(set) var isAsking = false

    private init() {
        let defaults = UserDefaults.standard
        let saved = defaults.data(forKey: Self.listKey).flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
        let list = saved.contains { $0.id == Profile.mainID }
            ? saved : [Profile(id: Profile.mainID, name: tr("Ben"), emoji: "😀", color: 0)] + saved
        let active = defaults.string(forKey: Self.activeKey).flatMap(UUID.init) ?? Profile.mainID
        all = list
        activeID = list.contains { $0.id == active } ? active : Profile.mainID
        isAsking = list.count > 1 && defaults.bool(forKey: Self.asksKey)
    }

    var active: Profile { all.first { $0.id == activeID } ?? all[0] }

    func save(_ profile: Profile) {
        if let index = all.firstIndex(where: { $0.id == profile.id }) { all[index] = profile } else { all.append(profile) }
        write()
    }

    /// İlk profil silinemez.
    func remove(_ id: UUID) {
        guard id != Profile.mainID else { return }
        all.removeAll { $0.id == id }
        write()
    }

    func open(_ id: UUID) {
        activeID = id
        UserDefaults.standard.set(id.uuidString, forKey: Self.activeKey)
    }

    func finishAsking() { isAsking = false }

    private func write() {
        if let data = try? JSONEncoder().encode(all) { UserDefaults.standard.set(data, forKey: Self.listKey) }
    }
}

/// Bir profilin yedekteki favorileri ve izledikleri.
struct ProfileBackup: Codable {
    let profile: Profile
    let library: SavedLibrary
    let progress: WatchProgress?
}
