import Foundation

extension [MediaItem] {
    /// Hesaplardaki aynı film ve diziler. Yalnızca birden fazla üyesi olan gruplar döner, üyeler geldikleri sırayla kalır.
    /// Eklentilerin listeleri hesaplardan ayrı gösterildiği için gruplara girmez.
    var sameTitles: [[MediaItem]] {
        var byName: [String: [(year: Int?, offset: Int)]] = [:]
        // Aynı ad birkaç kategoride geçer, ayıklama bir kez yapılır.
        var parsed: [String: (key: String, year: Int?)] = [:]
        for (offset, item) in enumerated() where item.addonID == nil {
            let title: (key: String, year: Int?)
            if let known = parsed[item.name] {
                title = known
            } else {
                let own = ProviderTitle(item.name)
                title = (own.name.titleKey, own.year)
                parsed[item.name] = title
            }
            if !title.key.isEmpty { byName[title.key, default: []].append((title.year, offset)) }
        }
        return byName.values.flatMap { entries -> [[MediaItem]] in
            guard entries.count > 1 else { return [] }
            // Hesaplar yılı bir yıl farklı yazabilir, daha uzak yıllar aynı adlı başka yapımlardır.
            var groups: [(last: Int, offsets: [Int])] = []
            for entry in entries.filter({ $0.year != nil }).sorted(by: { ($0.year!, $0.offset) < ($1.year!, $1.offset) }) {
                if let last = groups.last?.last, entry.year! - last <= 1 {
                    groups[groups.count - 1].offsets.append(entry.offset)
                    groups[groups.count - 1].last = entry.year!
                } else {
                    groups.append((entry.year!, [entry.offset]))
                }
            }
            let undated = entries.filter { $0.year == nil }.map(\.offset)
            var merged = groups.map(\.offsets)
            // Yılı yazmayan, ancak tek bir yapım varsa onunla birleşir.
            if merged.count == 1 { merged[0] += undated } else if !undated.isEmpty { merged.append(undated) }
            return merged.filter { $0.count > 1 }.map { offsets in offsets.sorted().map { self[$0] } }
        }
    }

    /// Aynı kategoride listede tek öğe olarak görünecek karşılıklar.
    func rows(from groups: [[MediaItem]]) -> [[MediaItem]] {
        groups.flatMap { group in
            Dictionary(grouping: group, by: \.categoryID).values.filter { $0.count > 1 }
        }
    }

    /// Bütün hesaplarda bulunanlar başta. Kalanlarda hesaplar sırayla birer birer gelir, biri ötekilerin önüne yığılmaz.
    func mixed(sourceCount: (MediaItem) -> Int) -> [MediaItem] {
        guard contains(where: { $0.sourceID != first?.sourceID || sourceCount($0) > 1 }) else { return self }
        let counted = enumerated().map { (offset: $0.offset, count: sourceCount($0.element), item: $0.element) }
        let shared = counted.filter { $0.count > 1 }.sorted { ($1.count, $0.offset) < ($0.count, $1.offset) }.map(\.item)
        var turns: [UUID?: Int] = [:]
        let single = counted.filter { $0.count <= 1 }
            .map { entry in
                let turn = turns[entry.item.sourceID, default: 0]
                turns[entry.item.sourceID] = turn + 1
                return (turn: turn, offset: entry.offset, item: entry.item)
            }
            .sorted { ($0.turn, $0.offset) < ($1.turn, $1.offset) }
            .map(\.item)
        return shared + single
    }
}
