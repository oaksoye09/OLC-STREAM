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
