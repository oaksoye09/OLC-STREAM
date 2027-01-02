import StreamCore
import SwiftUI

/// Kullanıcının kanal ve kategorilere verdiği adlar, film ve dizi adlarından gizlediği sözler, elle seçtiği yapım eşleşmeleri
/// ve akıllı listeleri. Yalnızca görünen adlar değişir: kategorinin yeri ve kanalın yayın akışı asıl adından bulunur.
@MainActor
@Observable
final class Names {
    static let shared = Names()
    static let channelsKey = "kanalAdlari"
    static let categoriesKey = "kategoriAdlari"
    static let wordsKey = "silinecekKelimeler"
    static let matchesKey = "eslesmeler"
    static let listsKey = "akilliListeler"
    static let plainKey = "sadeBasliklar"

    struct Match: Codable, Equatable {
        let id: String
        let poster: URL?
    }

    private(set) var channels: [String: String] = [:]
    private(set) var categories: [String: String] = [:]
    private(set) var words: [String] = []
    /// "TR:", "4K" gibi etiketler adlarda yazmaz.
    private(set) var isPlain = false
    private(set) var matches: [String: Match] = [:]
    private(set) var lists: [SmartList] = []
    @ObservationIgnored private var cleaned: [String: String] = [:]

    private init() { reload() }

    /// Yedek açılınca da çağrılır.
    func reload() {
        let defaults = UserDefaults.standard
        channels = defaults.dictionary(forKey: Self.channelsKey) as? [String: String] ?? [:]
        categories = defaults.dictionary(forKey: Self.categoriesKey) as? [String: String] ?? [:]
        words = defaults.stringArray(forKey: Self.wordsKey) ?? []
        isPlain = defaults.bool(forKey: Self.plainKey)
        matches = Self.read([String: Match].self, Self.matchesKey) ?? [:]
        lists = Self.read([SmartList].self, Self.listsKey) ?? []
        cleaned = [:]
    }

    private static func read<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static func write(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    // MARK: - Adlar

    func name(of item: MediaItem) -> String {
        let isLive = item.kind == .live
        if isLive, let own = channels[item.name] { return own }
        let words = isLive ? [] : self.words
        guard isPlain || !words.isEmpty else { return item.name }
        let key = isLive ? "k|\(item.name)" : item.name
        if let known = cleaned[key] { return known }
        let name = (isPlain ? item.name.withoutTags() : item.name).removingWords(words)
        cleaned[key] = name
        return name
    }

    func name(of category: MediaCategory) -> String { categories[category.id] ?? category.name }

    /// Listede tek satırda birleşen öteki hesapların kanalları da aynı adı alır. Boş ad, asıl adı geri getirir.
    func rename(_ items: [MediaItem], to name: String) {
        for item in items { channels[item.name] = name.isEmpty || name == item.name ? nil : name }
        UserDefaults.standard.set(channels, forKey: Self.channelsKey)
    }

    func rename(_ category: MediaCategory, to name: String) {
        categories[category.id] = name.isEmpty || name == category.name ? nil : name
        UserDefaults.standard.set(categories, forKey: Self.categoriesKey)
    }

    func setPlain(_ isOn: Bool) {
        isPlain = isOn
        cleaned = [:]
        UserDefaults.standard.set(isOn, forKey: Self.plainKey)
    }

    func setWords(_ new: [String]) {
        words = new
        cleaned = [:]
        UserDefaults.standard.set(new, forKey: Self.wordsKey)
    }

    // MARK: - Eşleşmeler

    private static func key(_ item: MediaItem) -> String { "\(item.kind.rawValue)|\(item.name)" }

    func match(of item: MediaItem) -> Match? { matches.isEmpty ? nil : matches[Self.key(item)] }

    func setMatch(_ title: TitleInfo?, for items: [MediaItem]) {
        for item in items { matches[Self.key(item)] = title.map { Match(id: $0.id, poster: $0.posterURL) } }
        Self.write(matches, Self.matchesKey)
    }

    // MARK: - Akıllı listeler

    func save(_ list: SmartList) {
        if let index = lists.firstIndex(where: { $0.id == list.id }) { lists[index] = list } else { lists.append(list) }
        Self.write(lists, Self.listsKey)
    }

    func setLists(_ new: [SmartList]) {
        lists = new
        Self.write(lists, Self.listsKey)
    }
}

@MainActor
extension MediaItem {
    /// Ekranda yazan ad.
    var shownName: String { Names.shared.name(of: self) }
}

@MainActor
extension MediaCategory {
    var shownName: String { Names.shared.name(of: self) }
}

@MainActor
extension Catalog.LiveSection {
    /// Ortak kategorinin adı sabittir, hesabın kendi kategorisinde kullanıcının verdiği ad yazar.
    var shownTitle: String {
        guard group == .other else { return title }
        return sections.compactMap { Names.shared.categories[$0.category.id] }.first ?? title
    }
}
