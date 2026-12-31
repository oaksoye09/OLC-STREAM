import Foundation
import Observation
import StreamCore

/// Canlı'daki kategorilerde kanalların sırası: kullanıcının dizdiği, hesapların verdiği ya da karışık.
@MainActor
@Observable
final class FilmChannelOrder {
    static let shared = FilmChannelOrder()
    static let storageKey = "kanalSiralari"
    static let firstKey = "filmKanallariBasta"

    enum Mode: String {
        /// Kullanıcının dizdiği kanallar başta, ötekiler hesapların sırasıyla.
        case own
        case accounts
        case mixed
    }

    /// Kategorilerin kimliğine göre seçilen sıra. Eskiden yalnızca "Film ve Dizi" karıştırılabiliyordu.
    private var modes = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String]
        ?? (UserDefaults.standard.bool(forKey: "filmKanallariKarisik") ? [LiveGroup.movies.rawValue: Mode.mixed.rawValue] : [:])
    {
        didSet { UserDefaults.standard.set(modes, forKey: Self.storageKey) }
    }
    /// Başa alınan kanalların kimlikleri, kullanıcının sırasıyla. Her kategori içinden kendi kanallarını alır.
    var first = UserDefaults.standard.stringArray(forKey: firstKey) ?? [] {
        didSet { UserDefaults.standard.set(first, forKey: Self.firstKey) }
    }
    private var seed = UInt64.random(in: .min ... .max)
    @ObservationIgnored private var known: [String: (key: String, channels: [MediaItem])] = [:]

    private init() {}

    /// Seçim yapılmadıysa kullanıcının dizdiği sıra, o da yoksa hesapların sırası.
    func mode(of section: Catalog.LiveSection) -> Mode {
        let mode = modes[section.id].flatMap(Mode.init(rawValue:)) ?? .own
        return mode == .own && chosen(in: section.channels).isEmpty ? .accounts : mode
    }

    /// Karışık her seçildiğinde yeni bir sıra gelir. Kullanıcının dizdiği sıra öteki seçimlerde de saklı kalır.
    func use(_ mode: Mode, in section: Catalog.LiveSection) {
        if mode == .mixed { seed = .random(in: .min ... .max) }
        modes[section.id] = mode.rawValue
    }

    /// Kategori yeniden açılınca, karışık seçiliyse başka kanallar öne gelir.
    func renew(_ section: Catalog.LiveSection) {
        if mode(of: section) == .mixed { seed = .random(in: .min ... .max) }
    }

    func arranged(_ section: Catalog.LiveSection) -> [MediaItem] {
        let mode = mode(of: section)
        guard mode != .accounts else { return section.channels }
        let order = mode == .mixed ? "\(seed)" : first.joined(separator: " ")
        let key = "\(order) \(section.channels.count) \(section.channels.first?.id ?? "") \(section.channels.last?.id ?? "")"
        if let known = known[section.id], known.key == key { return known.channels }
        let channels: [MediaItem]
        if mode == .mixed {
            // Bölümlerin sırası karıştırınca da korunur: önce sinema, sonra oyuncular, en sonda diziler.
            channels = section.parts.flatMap { $0.mixedByName(seed: seed) }
        } else {
            let chosen = chosen(in: section.channels)
            let ids = Set(chosen.map(\.id))
            channels = chosen + section.channels.filter { !ids.contains($0.id) }
        }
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
