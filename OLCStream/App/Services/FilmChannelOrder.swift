import Foundation
import Observation
import StreamCore

/// Canlı'daki kategorilerde kanalların sırası: başta kullanıcının seçtikleri kendi sırasıyla, ardından ötekiler
/// kendi düzeninde. "Film ve Dizi" karışık da gelebilir.
@MainActor
@Observable
final class FilmChannelOrder {
    static let shared = FilmChannelOrder()
    static let storageKey = "filmKanallariKarisik"
    static let firstKey = "filmKanallariBasta"

    private(set) var isMixed = UserDefaults.standard.bool(forKey: storageKey)
    /// Başa alınan kanalların kimlikleri, kullanıcının sırasıyla. Her kategori içinden kendi kanallarını alır.
    var first = UserDefaults.standard.stringArray(forKey: firstKey) ?? [] {
        didSet { UserDefaults.standard.set(first, forKey: Self.firstKey) }
    }
    private var seed = UInt64.random(in: .min ... .max)
    @ObservationIgnored private var known: [String: (key: String, channels: [MediaItem])] = [:]

    private init() {}

    /// Yeni bir karışık sıra.
    func mix() {
        seed = .random(in: .min ... .max)
        isMixed = true
        UserDefaults.standard.set(true, forKey: Self.storageKey)
    }

    /// Kategori yeniden açılınca, karışık seçiliyse başka kanallar öne gelir.
    func renew() {
        if isMixed { seed = .random(in: .min ... .max) }
    }

    /// Kategorinin kullanıcı sıralamasını siler, kanallar hesapların sırasına döner.
    func useAccountOrder(in section: Catalog.LiveSection) {
        let ids = Set(section.channels.map(\.id))
        first.removeAll(where: ids.contains)
        guard section.group == .movies else { return }
        isMixed = false
        UserDefaults.standard.set(false, forKey: Self.storageKey)
    }

    func isAccountOrder(in section: Catalog.LiveSection) -> Bool {
        !(isMixed && section.group == .movies) && chosen(in: section.channels).isEmpty
    }

    func arranged(_ section: Catalog.LiveSection) -> [MediaItem] {
        let isMixed = isMixed && section.group == .movies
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
