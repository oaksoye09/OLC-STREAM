extension Array where Element: Identifiable {
    /// Sıradaki (`+1`) veya önceki (`-1`) öğe. Listenin sonundan başına döner.
    public func neighbor(of element: Element, step: Int) -> Element? {
        guard count > 1, let index = firstIndex(where: { $0.id == element.id }) else { return nil }
        return self[((index + step) % count + count) % count]
    }
}
