import Foundation

/// Hesaplardaki aynı serinin filmleri: "Recep İvedik", "Recep İvedik 2"… Seri adlardan anlaşılır.
public struct FilmSeries: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// İzlenecek sırayla.
    public let films: [MediaItem]

    /// Bu kadar çok filmi olan ortak ad bir seri değil, sağlayıcının koyduğu bir etikettir.
    private static let limit = 40

    /// En çok filmi olan başta.
    public static func all(in films: [MediaItem]) -> [FilmSeries] {
        var groups: [String: [Film]] = [:]
        for film in films where film.kind == .movie {
            let film = Film(film)
            if !film.key.isEmpty { groups[film.key, default: []].append(film) }
        }
        return groups.compactMap { key, members in
            guard members.count > 1, members.contains(where: \.isMarked) else { return nil }
            var seen = Set<String>()
            let once = members.filter { seen.insert("\($0.nameKey)|\($0.year ?? 0)").inserted }
            guard Set(once.map(\.nameKey)).count > 1, once.count <= limit else { return nil }
            let title = once.min { ($0.head.count, $0.head) < ($1.head.count, $1.head) }?.head ?? key
            return FilmSeries(id: key, title: title, films: ordered(once).map(\.item))
        }
        .sorted { ($1.films.count, $0.title.searchKey) < ($0.films.count, $1.title.searchKey) }
    }

    /// Yılların hepsi biliniyorsa yıl, yoksa addaki numara.
    private static func ordered(_ films: [Film]) -> [Film] {
        let hasYears = films.allSatisfy { $0.year != nil }
        return films.sorted { first, second in
            let years = (first.year ?? 0, second.year ?? 0)
            let parts = (first.part ?? (first.nameKey == first.key ? 1 : 99), second.part ?? (second.nameKey == second.key ? 1 : 99))
            return hasYears
                ? (years.0, parts.0, first.nameKey) < (years.1, parts.1, second.nameKey)
                : (parts.0, years.0, first.nameKey) < (parts.1, years.1, second.nameKey)
        }
    }

    private struct Film {
        let item: MediaItem
        let nameKey: String
        let year: Int?
        /// Serinin adı.
        let head: String
        let key: String
        let part: Int?
        /// Adında numara, alt başlık veya bilinen bir seri var. Tek başına aynı ad seri sayılmaz.
        let isMarked: Bool

        init(_ item: MediaItem) {
            self.item = item
            let title = ProviderTitle(item.name)
            nameKey = title.name.titleKey
            year = title.year
            let found = SeriesName(title.name)
            part = found.part
            if let family = SeriesName.family(of: nameKey) {
                head = family
                key = family.titleKey
                isMarked = true
            } else {
                head = found.head
                // Tek harften seri olmaz.
                key = found.head.titleKey.count > 1 ? found.head.titleKey : ""
                isMarked = found.isMarked
            }
        }
    }
}

/// Film adının serisi ve kaçıncı film olduğu.
struct SeriesName: Equatable {
    let head: String
    let part: Int?
    let isMarked: Bool

    private static let romans = ["ii": 2, "iii": 3, "iv": 4, "v": 5, "vi": 6, "vii": 7, "viii": 8, "ix": 9, "x": 10]
    private static let words = [
        "one": 1, "two": 2, "three": 3, "four": 4, "bir": 1, "iki": 2, "uc": 3, "dort": 4, "birinci": 1, "ikinci": 2, "ucuncu": 3,
    ]
    private static let marks: Set<String> = ["part", "bolum", "chapter", "vol", "volume", "kisim", "episode"]

    /// Filmlerinin adında numara bulunmayan seriler.
    private static let families = [
        "Harry Potter", "Fantastik Canavarlar", "Star Wars", "Yıldız Savaşları", "Indiana Jones", "Karayip Korsanları",
        "Yüzüklerin Efendisi", "Açlık Oyunları", "Avengers", "Yenilmezler", "Jurassic Park", "Jurassic World", "Narnia Günlükleri",
        "Alacakaranlık Efsanesi", "Maymunlar Cehennemi", "Hızlı ve Öfkeli", "Görevimiz Tehlike", "Transformers", "John Wick", "Buz Devri",
    ].map { (name: $0, key: $0.titleKey) }

    static func family(of nameKey: String) -> String? { families.first { nameKey.hasPrefix($0.key) }?.name }

    init(_ name: String) {
        var head = name[...]
        var tail: Substring = ""
        let cuts = [":", " - ", " – "].compactMap { name.range(of: $0) }
        if let cut = cuts.min(by: { $0.lowerBound < $1.lowerBound }) {
            head = name[..<cut.lowerBound]
            tail = name[cut.upperBound...]
        }
        let parts = head.split(separator: " ")
        var kept = parts
        var number: Int?
        if parts.count > 1, let last = Self.number(parts[parts.count - 1], after: parts[parts.count - 2]) {
            // "John Wick 2", "Kill Bill Vol. 2"
            number = last
            kept.removeLast()
            if kept.count > 1, Self.marks.contains(kept[kept.count - 1].titleKey) { kept.removeLast() }
        } else if parts.count > 2, let last = parts.last, Self.marks.contains(last.titleKey),
            let ordinal = Self.number(parts[parts.count - 2], after: last)
        {
            // "Yaşam 2. Bölüm"
            number = ordinal
            kept.removeLast(2)
        } else if let index = parts.indices.dropFirst().first(where: { Int(parts[$0]).map { (2...15).contains($0) } ?? false }) {
            // "Transformers 3 Ay'ın Karanlık Yüzü"
            number = Int(parts[index])
            kept = Array(parts[..<index])
        }
        if number == nil {
            // "Dune: Bölüm İki"
            let words = tail.split(separator: " ")
            if words.count > 1, Self.marks.contains(words[0].titleKey) { number = Self.number(words[1], after: words[0]) }
        }
        self.head = kept.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -–:,."))
        part = number
        isMarked = number != nil || !tail.allSatisfy(\.isWhitespace)
    }

    /// Yazıyla olan sayılar yalnızca "Part", "Bölüm" gibi bir sözün yanında sayıdır.
    private static func number(_ word: Substring, after previous: Substring) -> Int? {
        let key = word.titleKey
        if let number = Int(key) { return (1...99).contains(number) ? number : nil }
        if let roman = romans[key], word == word.uppercased() { return roman }
        return marks.contains(previous.titleKey) ? words[key] : nil
    }
}

extension Substring {
    fileprivate var titleKey: String { String(self).titleKey }
}
