import Foundation

/// Canlı kanalların sade ana kategorileri. Hesabın kendi kategorileri bunların altında kalır.
public enum LiveGroup: String, CaseIterable, Sendable {
    case national = "Ulusal"
    case sport = "Spor"
    case news = "Haber"
    case movies = "Film ve Dizi"
    case documentary = "Belgesel"
    case kids = "Çocuk"
    case music = "Müzik"
    case religion = "Dini"
    case local = "Yerel"
    case radio = "Radyo"
    case abroad = "Yurt Dışı"
    case other = "Diğer"

    private static let sportStems = ["spor", "futbol", "football", "soccer", "formula", "f1", "motogp"]

    private static let stems: [(LiveGroup, [String])] = [
        (.national, ["ulusal", "national"]),
        (.sport, sportStems + ["bein"]),
        (.news, ["haber", "news"]),
        (.movies, ["film", "sinema", "dizi", "movie", "cine", "sine", "seriler", "series", "serial", "yesilcam", "boxoffice", "vod"]),
        (.documentary, ["belgesel", "documentar"]),
        (.kids, ["cocuk", "kids", "cizgi"]),
        (.music, ["muzik", "music"]),
        (.religion, ["dini", "islam", "religio"]),
        (.local, ["yerel", "bolgesel"]),
    ]

    private static let adultStems = ["xxx", "adult", "yetiskin", "erotik", "porn"]

    private static let countryCodes: Set<String> = [
        "de", "ger", "uk", "gb", "us", "usa", "fr", "nl", "be", "ch", "es", "pt", "ru", "ar", "az", "bg", "ro",
        "pl", "gr", "se", "dk", "ir", "ca", "br", "exyu",
    ]

    private static let countryStems = [
        "yurtdisi", "almanya", "german", "deutsch", "arap", "arab", "avrupa", "europe", "azerbaycan", "azerbaijan",
        "fransa", "france", "french", "hollanda", "netherland", "ingiltere", "english", "ispanya", "spain", "italya",
        "italy", "rusya", "russia", "yunan", "greece", "bulgar", "iran", "balkan",
    ]

    /// Adı birden fazla gruba uyan veya hiçbirine uymayan kategori `other` olur.
    public init(categoryName: String) {
        let groups = Self.candidates(categoryName: categoryName)
        self = groups.count == 1 ? groups[0] : .other
    }

    /// Bazı hesaplar kanal adının harflerini yıldızla gizler: "B**n Sp*rts".
    private static func readable(_ name: String) -> String {
        let key = name.plainLetters.searchKey
        guard key.contains("*") else { return key }
        return key.replacing(/\bb[e*][i*]n\b/, with: "bein").replacing(/\bs[p*][o*]r/, with: "spor")
    }

    private static func words(_ name: String) -> [String] {
        readable(name).split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    private static func has(_ words: [String], _ stems: [String]) -> Bool {
        words.contains { word in stems.contains { word.hasPrefix($0) } }
    }

    /// Önüne ülke veya paket adı bitişik yazılmış olabilir: "TRSinema", "PlusFilm".
    private static func namesFilms(_ word: String) -> Bool { ["sinema", "film", "yesilcam"].contains(where: word.contains) }

    static func isAdult(_ name: String) -> Bool { has(words(name), adultStems) }

    /// Kategori adının uyduğu gruplar, adda geçiş sırasıyla. Bilinmiyorsa boştur.
    static func candidates(categoryName: String) -> [LiveGroup] {
        let words = words(readable(categoryName).replacingOccurrences(of: "yurt disi", with: "yurtdisi"))
        if has(words, adultStems) { return [] }
        // Radyolar ülkesine bakılmadan tek yerde toplanır.
        if has(words, ["radyo", "radio"]) { return [.radio] }
        // "DE: Spor" bir spor kategorisi olsa da Türkiye'deki kanallarla karışmaz.
        if words.count > 1, let first = words.first, countryCodes.contains(first) { return [.abroad] }
        if has(words, countryStems) { return [.abroad] }

        var found: [LiveGroup] = []
        for word in words {
            for (group, stems) in stems where !found.contains(group) {
                if stems.contains(where: word.hasPrefix) || (group == .movies && namesFilms(word)) { found.append(group) }
            }
        }
        // "beIN" tek başına spordur, "Sinema: beIN" ise film kanallarıdır.
        if found.count > 1, !has(words, sportStems) { found.removeAll { $0 == .sport } }
        // "Aksiyon", "Netflix", "Oyuncular", "7/24" gibi kategoriler film ve dizi yayınlar.
        if found.isEmpty,
            !Genre.all(in: categoryName).isEmpty || !Platform.all(in: categoryName).isEmpty || ActorPhotos.isActorCategory(categoryName)
                || OwnFilmChannel.isAllDay(categoryName)
        {
            found = [.movies]
        }
        return found
    }

    /// Bilinen kanallar. Harf ve rakam ayrı yazılır: "TV8.5", "tv 8 5" olur.
    private static let channels: [String: LiveGroup] = {
        let names: [(LiveGroup, [String])] = [
            (.national, [
                "trt 1", "atv", "a tv", "kanal d", "show", "show tv", "star", "star tv", "now", "now tv", "fox", "fox tv", "tv 8", "tv 8 5",
                "tv 8 int", "kanal 7", "beyaz tv", "teve 2", "tv 360", "360", "360 tv", "a 2", "a 2 tv", "trt 2", "trt turk", "trt avaz",
                "trt kurdi", "trt 4 k", "euro d", "eurostar", "euro star", "atv avrupa", "show turk", "tv 4", "flash tv", "dmax", "tlc",
                "kanal 7 avrupa",
            ]),
            (.sport, [
                "nba tv", "fb tv", "gs tv", "bjk tv", "ts tv", "tjk tv", "tay tv", "bein max", "fenerbahce tv", "galatasaray tv",
            ]),
            (.news, [
                "ntv", "tv 100", "halk tv", "tele 1", "sozcu", "sozcu tv", "a para", "ekoturk", "krt", "krt tv", "ulke tv", "24 tv", "tv 24",
                "tvnet", "tv net", "benguturk", "bengu turk", "tv 5", "al jazeera", "trt world", "ekol tv", "cnbc e",
            ]),
            (.documentary, ["nat geo", "da vinci", "love nature", "bbc earth", "yaban tv", "iz tv", "animal planet"]),
            (.kids, ["trt diyanet cocuk", "duck tv", "disney junior", "disney channel", "disney jr", "nick jr"]),
            (.music, ["kral tv", "kral pop", "power tv", "number one", "number 1", "nr 1", "dream turk", "dream tv", "tatlises tv"]),
            (.movies, ["box office", "epic drama", "fx"]),
            (.religion, ["semerkand", "semerkand tv", "diyanet tv", "trt diyanet", "lalegul tv", "rehber tv", "dost tv", "kudus tv", "kabe tv", "mekke tv", "medine tv", "hilal tv", "meltem tv", "vav tv"]),
        ]
        return Dictionary(names.flatMap { group, names in names.map { ($0, group) } }, uniquingKeysWith: { first, _ in first })
    }()

    private static let channelStems: [(LiveGroup, [String])] = [
        (.kids, ["cocuk", "cizgi", "kids", "cartoon", "minika", "nickelodeon", "nicktoon", "boomerang", "baby", "pepee", "moonbug", "jimjam", "zarok"]),
        (.documentary, ["belgesel", "documentar", "discovery", "geographic", "history", "viasat", "docubox"]),
        (.movies, ["sinema", "film", "movie", "cine", "yesilcam", "dizi", "series", "netflix", "hbo", "axn"]),
        (.sport, ["spor", "eurosport", "ssport", "futbol", "football", "soccer", "ufc", "wwe", "formula", "f1", "motogp"]),
        (.news, ["haber", "news", "cnn", "bloomberg"]),
        (.music, ["muzik", "music", "powerturk", "mtv", "mezzo", "vh1", "kralpop", "akustik", "konser"]),
    ]

    /// Filmleri kesintisiz yayınlanan oyuncular ile yapımlar. Kanala adları verilir ("Kemal Sunal HD").
    private static let actors: Set<String> = [
        "adile nasit", "ahmet kural", "ata demirer", "ayhan isik", "aydemir akbas", "bulut aras", "cem yilmaz", "cuneyt arkin",
        "demet akbag", "ediz hun", "engin gunaydin", "fatma girik", "fikret hakan", "filiz akin", "haluk bilginer",
        "hababam sinifi", "halit akcatepe", "hulya kocyigit", "ilyas salman", "kadir inanir", "kartal tibet", "kemal sunal",
        "levent kirca", "metin akpinar", "munir ozkul", "murat cemcir", "necati sasmaz", "nejat uygur",
        "ozcan deniz", "recep ivedik", "sadri alisik", "sahan gokbakar", "sener sen", "sevket altug", "tarik akan", "turkan soray",
        "eyyvah eyvah", "eyvah eyvah", "kurtlar vadisi", "arka sokaklar", "avrupa yakasi", "dugun dernek", "organize isler", "vizontele",
        "kolpacino", "cakallarla dans", "deli yurek", "cennet mahallesi", "akasya duragi", "yaprak dokumu", "cocuklar duymasin", "leyla ile",
        "vahi oz", "yilmaz erdogan", "yilmaz guney", "zeki alasya", "zeki metin", "malkocoglu", "kara murat", "turist omer", "battal gazi",
        "adam sandler", "al pacino", "angelina jolie", "antonio banderas", "arnold schwarzenegger", "ben affleck", "ben stiller", "brad pitt",
        "bruce lee", "bruce willis", "bud spencer", "cameron diaz", "charlie chaplin", "christian bale", "chuck norris", "clint eastwood",
        "daniel craig", "denzel washington", "dolph lundgren", "donnie yen", "dwayne johnson", "eddie murphy", "gerard butler",
        "harrison ford", "hugh jackman", "jackie chan", "james bond", "jason momoa", "jason statham", "jean claude", "jennifer aniston",
        "jennifer lopez", "jet li", "jim carrey", "john travolta", "john wayne", "johnny depp", "julia roberts", "keanu reeves",
        "kevin costner", "kevin hart", "leonardo dicaprio", "liam neeson", "louis de funes", "mark wahlberg", "matt damon", "matthew mcconaughey",
        "mel gibson", "michael caine", "morgan freeman", "mr bean", "nicolas cage", "owen wilson", "robert de", "robert downey", "robin williams",
        "russell crowe", "ryan gosling", "ryan reynolds", "samuel l", "sandra bullock", "scarlett johansson", "sean connery", "steven seagal",
        "sylvester stallone", "terence hill", "tom cruise", "tom hanks", "tom hardy", "van damme", "vin diesel", "will smith",
        "aamir khan", "salman khan", "shah rukh", "shahrukh khan",
    ]

    /// Baştaki ve sondaki kalite ve ülke yazıları kanalın adı değildir.
    private static let noise: Set<String> = ["tr", "hd", "fhd", "uhd", "sd", "hevc", "h", "265", "raw", "vip", "yedek", "full", "hq", "lq", "1080", "720", "p"]

    /// Adından türü anlaşılan kanal. Emin olunamazsa boştur.
    init?(channelName: String) {
        let words = Self.words(channelName)
        guard !Self.has(words, Self.adultStems) else { return nil }
        // "DE: ProSieben" yabancı, "BE Yılmaz" değil: kod ayraçla biter.
        if let mark = channelName.firstIndex(where: { ":|]".contains($0) }) {
            let code = String(channelName[..<mark]).searchKey.filter(\.isLetter)
            if Self.countryCodes.contains(code) {
                self = .abroad
                return
            }
        }
        if Self.has(words, ["radyo", "radio"]) {
            self = .radio
            return
        }
        if let (group, _) = Self.channelStems.first(where: { Self.has(words, $0.1) }) {
            self = group
            return
        }
        var parts = words.flatMap(Self.parts)
        while let first = parts.first, Self.noise.contains(first) || (first == "4" && parts.dropFirst().first == "k") {
            parts.removeFirst(first == "4" ? 2 : 1)
        }
        while let last = parts.last, Self.noise.contains(last) || (last == "k" && parts.dropLast().last == "4" && parts.count > 4) {
            parts.removeLast(last == "k" ? 2 : 1)
        }
        // Ulusal kanalın adı bütünüyle uymalı ("Star" ama "Star Gurme" değil), ötekilerin adı uzayabilir ("NBA TV 2").
        if let group = Self.channels[parts.joined(separator: " ")] {
            self = group
            return
        }
        for length in stride(from: min(3, parts.count - 1), to: 1, by: -1) {
            if let group = Self.channels[parts.prefix(length).joined(separator: " ")], group != .national {
                self = group
                return
            }
        }
        if Self.namesActor(parts) {
            self = .movies
            return
        }
        // Hesapların kendi hazırladığı kanallar: "En Çok İzlenenler" film, "En Güzel Adalar" doğa görüntüsü yayınlar.
        let phrase = words.joined(separator: " ")
        if phrase.contains("en guzel") {
            self = .documentary
            return
        }
        if ["en cok izlenen", "en yuksek puanli", "imdb", "vizyondakiler"].contains(where: phrase.contains) || OwnFilmChannel.isAllDay(channelName) {
            self = .movies
            return
        }
        if parts.count == 2, parts[0] == "bein", Int(parts[1]) != nil {
            self = .sport
            return
        }
        return nil
    }

    /// Oyuncunun veya dizinin adını taşıyan kanal: "Kemal Sunal HD". Sağlayıcı kendisi hazırlar.
    static func isActorChannel(_ name: String) -> Bool { namesActor(words(name).flatMap(parts)) }

    /// Film kategorisinde yayıncısı bulunan kanalların adında geçenler.
    private static let broadcasters = [
        "tv", "trt", "bein", "digiturk", "dsmart", "smart", "tivibu", "blutv", "exxen", "gain", "tabii", "salon", "paramount", "warner", "amc",
        "sundance", "sony", "tnt", "syfy", "universal", "starz", "showtime", "tcm", "sky", "fox", "disney", "star", "comedy", "epic", "box",
    ]

    /// Film kategorisindeki, hiçbir yayıncıya benzemeyen kanal: "Komedi", "Müjde Ar". Her sağlayıcı içine kendi filmlerini koyar.
    static func isMadeByProvider(_ name: String) -> Bool {
        let words = words(name)
        let phrase = words.joined(separator: " ")
        if ["en cok izlenen", "en yuksek puanli", "imdb", "vizyondakiler"].contains(where: phrase.contains) { return true }
        return LiveGroup(channelName: name) == nil && !has(words, broadcasters)
    }

    /// Sonunda "TV" yazsa da yazmasa da aynı olan kanallar: "Now" ile "Now TV", "Star" ile "Star TV".
    static let namesWithOptionalTV: Set<String> = Set(channels.keys.compactMap { name in
        guard name.hasSuffix(" tv") else { return nil }
        let short = String(name.dropLast(3))
        return channels[short] == channels[name] ? name.filter { $0 != " " } : nil
    })

    /// Spor listesindeki yeri: 0 "beIN Sports 1", 1 öteki beIN kanalları, 2 kalanlar.
    static func beinRank(_ name: String) -> Int {
        let parts = words(name).flatMap(parts)
        guard let bein = parts.firstIndex(where: { $0.hasPrefix("bein") }) else { return 2 }
        let rest = parts[(bein + 1)...].drop { $0 == "sport" || $0 == "sports" || $0 == "spor" }
        // "beIN Sports 4K" dördüncü kanal değildir.
        if rest.dropFirst().first == "k" { return 1 }
        return rest.first.flatMap { Int($0) }.map { $0 < 10 } == true ? 0 : 1
    }

    /// `actors` içindeki dizi ve film adları. Oyuncu değildirler.
    private static let shows: Set<String> = [
        "kurtlar vadisi", "arka sokaklar", "avrupa yakasi", "deli yurek", "cennet mahallesi", "akasya duragi", "yaprak dokumu",
        "cocuklar duymasin", "leyla ile", "mr bean",
    ]
    private static let filmSeries: Set<String> = [
        "hababam sinifi", "recep ivedik", "eyyvah eyvah", "eyvah eyvah", "dugun dernek", "organize isler", "vizontele", "kolpacino",
        "cakallarla dans", "malkocoglu", "kara murat", "turist omer", "battal gazi", "james bond",
    ]

    static func isShowChannel(_ name: String) -> Bool { names(shows, in: name) }

    static func isFilmSeriesChannel(_ name: String) -> Bool { names(filmSeries, in: name) }

    /// "Dizi Smart", "TR Dizi". "Seriler" film serisi de olabildiği için sayılmaz.
    static func mentionsShows(_ name: String) -> Bool { has(words(name), ["dizi", "series"]) }

    static func mentionsFilms(_ name: String) -> Bool { words(name).contains { namesFilms($0) || has([$0], ["movie", "cine", "sine"]) } }

    /// Hesabın kategorisini bildirmediği film kanalları: "Realbox Vizyon", "Realbox Comedy", "Realbox DRAM".
    /// Aynı markanın en az üç kanalı film türü taşıyorsa markanın hepsi film kanalıdır.
    static func filmBrands(in names: [String]) -> Set<String> {
        var counts: [String: Int] = [:]
        for name in names where has(Array(words(name).dropFirst()), filmGenres) {
            if let brand = brand(of: name) { counts[brand, default: 0] += 1 }
        }
        return Set(counts.filter { $0.value >= 3 }.keys)
    }

    /// Kanal adının ülke önekinden sonraki ilk sözü.
    static func brand(of name: String) -> String? {
        let words = words(name)
        return words.count > 1 && words[0] == "tr" ? words[1] : words.first
    }

    private static let filmGenres = [
        "vizyon", "aksiyon", "action", "bilim", "komedi", "comedy", "dram", "fantas", "korku", "horror", "gerilim", "thriller",
        "animasyon", "romantik", "romance", "macera", "adventure", "western", "suc", "crime",
    ]

    private static func names(_ titles: Set<String>, in name: String) -> Bool {
        let parts = words(name).flatMap(parts)
        return zip(parts, parts.dropFirst()).contains { titles.contains("\($0) \($1)") } || parts.contains(where: titles.contains)
    }

    private static func namesActor(_ parts: [String]) -> Bool {
        zip(parts, parts.dropFirst()).contains { actors.contains("\($0) \($1)") } || parts.contains(where: actors.contains)
    }

    /// "tv8" → "tv", "8".
    private static func parts(_ word: String) -> [String] {
        var parts: [String] = []
        for character in word {
            if let last = parts.last?.last, last.isNumber == character.isNumber {
                parts[parts.count - 1].append(character)
            } else {
                parts.append(String(character))
            }
        }
        return parts
    }
}
