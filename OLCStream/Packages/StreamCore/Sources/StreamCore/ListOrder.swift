import Foundation

extension Sequence {
    /// Kaydedilen sıraya göre dizer. Sırada olmayanlar (sonradan gelenler) kendi düzenleriyle sona kalır.
    public func arranged(by order: [String], id: (Element) -> String) -> [Element] {
        guard !order.isEmpty else { return Array(self) }
        let places = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return enumerated()
            .map { (place: places[id($1)] ?? .max, offset: $0, element: $1) }
            .sorted { ($0.place, $0.offset) < ($1.place, $1.offset) }
            .map(\.element)
    }
}

extension Array {
    /// Sürüklenen satırdan sonra saklanacak sıra. Listenin yalnızca elle dizilen başı yazılır, kalanı kendi sırasında gelir.
    public func movedOrder(from: IndexSet, to: Int, stored: Int, id: (Element) -> String) -> [String] {
        let moved = from.sorted().map { self[$0] }
        let place = to - from.filter { $0 < to }.count
        var rest = indices.filter { !from.contains($0) }.map { self[$0] }
        rest.insert(contentsOf: moved, at: place)
        return rest.prefix(Swift.max(stored, place + moved.count)).map(id)
    }
}

extension Collection where Element == MediaItem {
    /// Hesaplar sırayla: her hesabın kendi sırası korunur, çok ekleyen hesap ötekileri aşağı itmez.
    public func alternatingSources() -> [MediaItem] {
        var order: [UUID?] = []
        var bySource: [UUID?: [MediaItem]] = [:]
        for item in self {
            if bySource[item.sourceID] == nil { order.append(item.sourceID) }
            bySource[item.sourceID, default: []].append(item)
        }
        let longest = bySource.values.map(\.count).max() ?? 0
        return (0..<longest).flatMap { place in
            order.compactMap { source in bySource[source].flatMap { place < $0.count ? $0[place] : nil } }
        }
    }
}
