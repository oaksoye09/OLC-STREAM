import Foundation
import Observation
import StreamCore

/// Canlı'daki kategorilerde kanalların sırası: başta kullanıcının seçtikleri kendi sırasıyla, ardından ötekiler
/// kendi düzeninde ya da karışık.
@MainActor
@Observable
final class FilmChannelOrder {
    static let shared = FilmChannelOrder()
    static let storageKey = "karisikKategoriler"
    static let firstKey = "filmKanallariBasta"

    /// Karışık gelen kategorilerin kimlikleri. Eskiden yalnızca "Film ve Dizi" karıştırılabiliyordu.
    private var mixed = Set(
        UserDefaults.standard.stringArray(forKey: storageKey)
            ?? (UserDefaults.standard.bool(forKey: "filmKanallariKarisik") ? [LiveGroup.movies.rawValue] : [])
    ) {
        didSet { UserDefaults.standard.set(mixed.sorted(), forKey: Self.storageKey) }
    }
    /// Başa alınan kanalların kimlikleri, kullanıcının sırasıyla. Her kategori içinden kendi kanallarını alır.
    var first = UserDefaults.standard.stringArray(forKey: firstKey) ?? [] {
        didSet { UserDefaults.standard.set(first, forKey: Self.firstKey) }
    }
    private var seed = UInt64.random(in: .min ... .max)
    @ObservationIgnored private var known: [String: (key: String, channels: [MediaItem])] = [:]

    private init() {}

    /// Yeni bir karışık sıra.
    func mix(_ section: Catalog.LiveSection) {
        seed = .random(in: .min ... .max)
        mixed.insert(section.id)
    }

    func isMixed(_ section: Catalog.LiveSection) -> Bool { mixed.contains(section.id) }

    /// Kategori yeniden açılınca, karışık seçiliyse başka kanallar öne gelir.
    func renew(_ section: Catalog.LiveSection) {
        if isMixed(section) { seed = .random(in: .min ... .max) }
    }

    /// Kategorinin kullanıcı sıralamasını siler, kanallar hesapların sırasına döner.
    func useAccountOrder(in section: Catalog.LiveSection) {
        let ids = Set(section.channels.map(\.id))
        first.removeAll(where: ids.contains)
        mixed.remove(section.id)
    }

    func isAccountOrder(in section: Catalog.LiveSection) -> Bool {
        !isMixed(section) && chosen(in: section.channels).isEmpty
    }

    func arranged(_ section: Catalog.LiveSection) -> [MediaItem] {
        let isMixed = isMixed(section)
        guard isMixed || !first.isEmpty else { return section.channels }
        let key = "\(isMixed ? seed : 0) \(first.joined(separator: " ")) \(section.channels.count) \(section.channels.first?.id ?? "") \(section.channels.last?.id ?? "")"
        if let known = known[section.id], known.key == key { return known.channels }
        let chosen = chosen(in: section.channels)
        let ids = Set(chosen.map(\.id))
        // Bölümlerin sırası karıştırınca da korunur: önce sinema, sonra oyuncular, en sonda diziler.
        let others = section.parts.flatMap { part in
            let part = part.filter { !ids.contains($0.id) }
            return isMixed ? part.mixedByName(seed: seed) : part
        }
        let channels = chosen + others
        known[section.id] = (key, channels)
        return channels
    }

    /// Bir kategorinin başa alınanlarını yeniden dizer, ötekilerinkine dokunmaz.
    func arrange(_ ids: [String]) {
        let moved = Set(ids)
        first = first.filter { !moved.contains($0) } + ids
    }

    /// Başa alınanlardan listede bulunanlar. Silinen hesabın kanalı atlanır.
    func chosen(in channels: [MediaItem]) -> [MediaItem] {
        let wanted = Set(first)
        let found = Dictionary(channels.lazy.filter { wanted.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return first.compactMap { found[$0] }
    }
}
