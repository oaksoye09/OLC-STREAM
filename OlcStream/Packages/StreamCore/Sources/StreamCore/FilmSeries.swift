import Foundation

/// Hesaplardaki aynı serinin filmleri ("Recep İvedik", "Recep İvedik 2") veya aynı evrenin dizileri ("CSI: Miami", "CSI: NY").
/// Seri adlardan anlaşılır.
public struct FilmSeries: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    /// İzlenecek sırayla filmler veya diziler.
    public let films: [MediaItem]

    /// Bu kadar çok filmi olan ortak ad bir seri değil, sağlayıcının koyduğu bir etikettir.
    private static let limit = 40

    /// Listedeki bütün seriler. Hesaplarda ortak olan film bir kez sayılır.
    public static func all(in catalog: Catalog) -> [FilmSeries] {
        all(in: catalog.oncePerTitle(catalog.sections.flatMap(\.items)))
    }

    /// En çok filmi olan başta. Kanallar sayılmaz.
    public static func all(in items: [MediaItem]) -> [FilmSeries] {
        var groups: [String: [Film]] = [:]
        for item in items where item.kind != .live {
            let film = Film(item)
            if !film.key.isEmpty { groups[film.key, default: []].append(film) }
        }
        return groups.compactMap { key, members in
            guard members.count > 1, members.contains(where: \.isMarked) else { return nil }
            let once = once(members)
            guard Set(once.map(\.nameKey)).count > 1, once.count <= limit else { return nil }
            return FilmSeries(id: key, title: title(of: members) ?? key, films: ordered(once).map(\.item))
        }
        .sorted { ($1.films.count, $0.title.searchKey) < ($0.films.count, $1.title.searchKey) }
    }

    /// Hesaplar aynı filmi başka türlü yazar: "Orumcek Adam 2", "Örümcek Adam 2: Doktor Ahtapot (2004)".
    private static func once(_ members: [Film]) -> [Film] {
        var kept: [Film] = []
        // Alt başlığı olmayan sona kalır, hangisinin aynısı olduğu ancak ötekiler bilinince anlaşılır.
        for film in members.filter({ !$0.isBare }) + members.filter(\.isBare) {
            guard let index = kept.firstIndex(where: { $0.isSame(as: film) }) else {
                kept.append(film)
                continue
            }
            if kept[index].year == nil { kept[index].year = film.year }
        }
        return kept
    }

    /// Hesapların bir kısmı Türkçe harf kullanmaz. "Orumcek Adam" yerine "Örümcek Adam" seçilir.
    private static func title(of members: [Film]) -> String? {
        func rank(_ head: String) -> (Int, Int, String) {
            (head == head.uppercased() ? 1 : 0, -head.unicodeScalars.filter { !$0.isASCII }.count, head)
        }
        return members.map(\.head).min { rank($0) < rank($1) }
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
        var year: Int?
        /// Serinin adı.
        let head: String
        let key: String
        let part: Int?
        /// Adında numara, alt başlık veya bilinen bir seri var. Tek başına aynı ad seri sayılmaz.
        let isMarked: Bool
        /// Adın numaradan önceki bölümü ve numarası. Numarasız ilk film birincidir.
        private let ownKey: String
        private let ownPart: Int?
        /// Adında seri ve numaradan başka bir şey yok.
        let isBare: Bool

        init(_ item: MediaItem) {
            self.item = item
            let title = ProviderTitle(item.name)
            nameKey = title.name.titleKey
            year = title.year
            let found = SeriesName(title.name)
            part = found.part
            ownKey = found.head.titleKey
            ownPart = found.part ?? (nameKey == ownKey ? 1 : nil)
            isBare = nameKey == found.head.titleKey || nameKey == found.head.titleKey + (found.part.map(String.init) ?? "")
            if let family = SeriesName.family(of: nameKey, kind: item.kind) {
                head = family
                key = family.titleKey
                isMarked = true
            } else {
                head = found.head
                // Tek harften seri olmaz. "Netflix: Ad" bir seri değil, platformdur.
                let isNamed = ownKey.count > 1 && (item.kind == .movie || Platform.all(in: found.head).isEmpty)
                key = isNamed ? found.head.titleKey : ""
                isMarked = found.isMarked
            }
        }

        func isSame(as other: Film) -> Bool {
            // Ülkelerin vizyon tarihleri bir yıl oynayabilir.
            if let year, let theirs = other.year, abs(year - theirs) > 1 { return false }
            if nameKey == other.nameKey { return true }
            // "Açlık Oyunları 3: Bölüm 1" ile "Bölüm 2" ayrı filmdir, bu yüzden birinin alt başlıksız olması gerekir.
            // Dizilerde numara sıra bildirmez.
            guard item.kind == .movie, isBare || other.isBare, let ownPart else { return false }
            return ownPart == other.ownPart && ownKey == other.ownKey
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

    /// Aynı evrenin adları birbirine benzemeyen dizileri. `starts` adın başı, `names` adın tamamıdır.
    private static let shows: [(name: String, starts: [String], names: Set<String>)] = [
        ("Star Trek", ["startrek", "uzayyolu"], []),
        ("Star Wars", ["starwars", "yildizsavaslari", "themandalorian", "mandalorian", "obiwankenobi", "thebookofbobafett"],
            ["andor", "ahsoka", "theacolyte", "skeletoncrew"]),
        ("Marvel", ["marvel", "agentsofshield", "shehulk", "agathaallalong", "wandavision", "daredevil", "jessicajones", "msmarvel"],
            ["loki", "moonknight", "hawkeye", "lukecage", "ironfist", "thepunisher", "thedefenders", "secretinvasion", "ironheart"]),
        ("Arrow evreni", ["legendsoftomorrow", "dcslegendsoftomorrow"], ["arrow", "theflash", "supergirl", "batwoman"]),
        ("The Walking Dead", ["thewalkingdead", "fearthewalkingdead", "talesofthewalkingdead"], []),
        ("Game of Thrones", ["gameofthrones", "tahtoyunlari", "houseofthedragon", "aknightofthesevenkingdoms"], []),
        ("Breaking Bad", ["bettercallsaul"], ["breakingbad"]),
        ("Yellowstone", [], ["yellowstone", "1883", "1923"]),
        ("The Vampire Diaries", ["thevampirediaries", "vampirgunlukleri"], ["theoriginals", "legacies"]),
        ("Dexter", ["dexternewblood", "dexteroriginalsin", "dexterresurrection"], ["dexter"]),
        ("One Chicago", [], ["chicagofire", "chicagopd", "chicagomed", "chicagojustice"]),
        ("FBI", ["fbimostwanted", "fbiinternational"], ["fbi"]),
        ("CSI", ["csi"], []),
        ("NCIS", ["ncis"], []),
        ("Law & Order", ["laworder", "lawandorder"], []),
        ("The Big Bang Theory", ["thebigbangtheory", "georgieandmandysfirstmarriage", "georgiemandysfirstmarriage"], ["youngsheldon"]),
        ("The Witcher", ["thewitcher"], []),
        ("La Casa de Papel", ["lacasadepapel", "moneyheist"], ["berlin"]),
        ("Power", ["powerbook"], ["power"]),
        ("The Boys", [], ["theboys", "genv"]),
        ("Grey's Anatomy", ["greysanatomy"], ["privatepractice", "station19"]),
        ("Vikings", ["vikingsvalhalla"], ["vikings"]),
        ("How I Met Your Mother", ["howimetyourmother", "howimetyourfather"], []),
        ("Doctor Who", ["doctorwho"], ["torchwood"]),
        ("Stargate", ["stargate"], []),
        ("American Horror Story", ["americanhorrorstor"], []),
        ("Kurtlar Vadisi", ["kurtlarvadisi"], []),
        ("Diriliş ve Kuruluş", ["dirilisertugrul", "kurulusosman", "kurulusorhan"], []),
        ("Büyük Selçuklu", ["uyanisbuyukselcuklu", "alparslanbuyukselcuklu"], []),
        ("Naruto", ["naruto", "boruto"], []),
        ("Dragon Ball", ["dragonball"], []),
        ("Pokémon", ["pokemon"], []),
        ("Ben 10", ["ben10"], []),
    ]

    static func family(of nameKey: String, kind: MediaKind) -> String? {
        if kind == .movie { return families.first { nameKey.hasPrefix($0.key) }?.name }
        return shows.first { show in show.names.contains(nameKey) || show.starts.contains(where: nameKey.hasPrefix) }?.name
    }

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
