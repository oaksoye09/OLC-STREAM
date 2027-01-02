import Foundation

/// M3U / M3U8 kanal listesi okuyucusu.
public enum M3UPlaylist {
    public static func catalog(from data: Data) throws -> Catalog {
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: Unicode.ASCII.self)
        return try catalog(from: text)
    }

    public static func catalog(from text: String) throws -> Catalog {
        var categories: [MediaCategory] = []
        var knownCategories = Set<String>()
        var items: [MediaItem] = []
        var occurrences: [String: Int] = [:]
        var pending: Entry?
        var pendingGroup: String?

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            if line.isEmpty { continue }

            // Bu etiketler yalnızca tek bir yayının parça listesinde bulunur, kanal listesinde değil.
            if line.hasPrefix("#EXT-X-TARGETDURATION") || line.hasPrefix("#EXT-X-STREAM-INF") {
                throw SourceError.notAPlaylist
            }
            if line.hasPrefix("#EXTINF:") {
                pending = Entry(line: line)
                continue
            }
            if line.hasPrefix("#EXTGRP:") {
                pendingGroup = line.dropFirst("#EXTGRP:".count).trimmingCharacters(in: .whitespaces)
                continue
            }
            if line.hasPrefix("#") { continue }

            defer {
                pending = nil
                pendingGroup = nil
            }
            guard let url = URL(webAddress: line) else { continue }

            let group = [pending?.attributes["group-title"], pendingGroup]
                .compactMap { $0 }.first { !$0.isEmpty }
            let categoryID = group ?? Catalog.uncategorizedID
            if let group, knownCategories.insert(group).inserted {
                categories.append(MediaCategory(id: group, name: group))
            }
            let name = [pending?.name, pending?.attributes["tvg-name"]]
                .compactMap { $0 }.first { !$0.isEmpty } ?? tr("Adsız yayın")

            // Kimlik adresten türetilmez, çünkü adreste parola olabilir ve kimlik diske yazılır.
            let base = "\(categoryID)|\(name)"
            let count = occurrences[base, default: 0]
            occurrences[base] = count + 1
            items.append(
                MediaItem(
                    id: count == 0 ? base : "\(base)|\(count + 1)",
                    kind: .live,
                    name: name,
                    artworkURL: pending?.attributes["tvg-logo"].flatMap(URL.init(webAddress:)),
                    categoryID: categoryID,
                    directURL: url
                ))
        }

        guard !items.isEmpty else { throw SourceError.notAPlaylist }
        return Catalog(categories: categories, items: items)
    }

    /// `#EXTINF:-1 tvg-logo="..." group-title="A, B",Kanal adı`
    private struct Entry {
        var attributes: [String: String] = [:]
        var name = ""

        init(line: String) {
            var rest = line.dropFirst("#EXTINF:".count)
            // Adı ayıran virgül, tırnak dışındaki ilk virgüldür.
            var insideQuotes = false
            var header = rest
            if let comma = rest.firstIndex(where: { character in
                if character == "\"" { insideQuotes.toggle() }
                return character == "," && !insideQuotes
            }) {
                header = rest[..<comma]
                name = rest[rest.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            }
            rest = header
            while let equals = rest.range(of: "=\"") {
                let key = rest[..<equals.lowerBound].split(separator: " ").last.map { $0.lowercased() }
                let value = rest[equals.upperBound...]
                guard let end = value.firstIndex(of: "\"") else { break }
                if let key { attributes[key] = value[..<end].trimmingCharacters(in: .whitespaces) }
                rest = value[value.index(after: end)...]
            }
        }
    }
}
