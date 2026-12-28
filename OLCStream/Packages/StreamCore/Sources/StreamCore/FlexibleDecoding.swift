import Foundation

// Xtream sunucuları aynı alanı kimi zaman sayı, kimi zaman metin olarak gönderir ve
// boş listeleri `null`, `{}` veya `false` ile anlatır. Buradaki yardımcılar bunları hoş görür.

extension KeyedDecodingContainer {
    func text(_ key: Key) -> String? {
        if let value = try? decode(String.self, forKey: key) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let value = try? decode(Int.self, forKey: key) { return String(value) }
        return nil
    }

    func integer(_ key: Key) -> Int? {
        if let value = try? decode(Int.self, forKey: key) { return value }
        return text(key).flatMap { Int($0) }
    }

    func webURL(_ key: Key) -> URL? {
        text(key).flatMap(URL.init(webAddress:))
    }

    func list<Element: Decodable>(_ key: Key, of type: Element.Type) -> [Element] {
        (try? decode(LossyList<Element>.self, forKey: key))?.elements ?? []
    }
}

extension URL {
    /// Yalnızca http ve https adreslerini kabul eder.
    public init?(webAddress: String) {
        guard let url = URL(string: webAddress), let scheme = url.scheme?.lowercased(),
            ["http", "https"].contains(scheme), url.host != nil
        else { return nil }
        self = url
    }
}

/// Bozuk öğeleri atlayan liste. Numaralı sözlük olarak gelen listeleri de okur.
struct LossyList<Element: Decodable>: Decodable {
    let elements: [Element]

    private struct Attempt: Decodable {
        let value: Element?

        init(from decoder: any Decoder) throws {
            value = try? Element(from: decoder)
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let list = try? container.decode([Attempt].self) {
            elements = list.compactMap(\.value)
        } else if let numbered = try? container.decode([String: Attempt].self) {
            elements = numbered
                .compactMap { key, attempt in Int(key).flatMap { index in attempt.value.map { (index, $0) } } }
                .sorted { $0.0 < $1.0 }
                .map(\.1)
        } else {
            elements = []
        }
    }
}
