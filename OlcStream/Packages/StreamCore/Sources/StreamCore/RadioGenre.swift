import Foundation

/// Radyo türleri. Radyonun adından ve listeye yazılmış etiketlerinden bulunur, bir radyo birden fazla türde olabilir.
public enum RadioGenre: String, CaseIterable, Identifiable, Sendable {
    case turkishPop, arabesk, turkishFolk, turkishClassical, pop, hits, slow, nostalgia, fifties, seventies
    case eighties, nineties, twoThousands, twentyTens, rock, metal, punk, indie, rap, rnb, funk, disco
    case dance, house, techno, trance, electronic, bass, chill, lounge, lofi, relax, ambient, summer, latin
    case reggaeton, reggae, jazz, blues, country, folk, world, arabic, kurdish, greek,
        indian, persian, azerbaijani, balkan, russian, african,
        bulgarian, romanian, serbian, albanian, georgian, armenian, ukrainian, polish,
        german, celtic, portuguese, brazilian, mexican, jewish, chinese,
        asian, flamenco, french, italian, classical, opera
    case piano, soundtrack, gregorian, islamic, christian, christmas, news, talk, comedy, sport, kids

    public var id: String { rawValue }

    /// Bir ülkenin ya da halkın müziği. Listede kendi başlığı altında durur.
    public static let ofCountries: [RadioGenre] = [
        .turkishPop, .arabesk, .turkishFolk, .turkishClassical, .kurdish, .azerbaijani,
        .greek, .bulgarian, .russian, .ukrainian, .romanian, .balkan, .serbian, .albanian, .georgian, .armenian,
        .arabic, .persian, .indian, .jewish, .italian, .french, .flamenco, .portuguese, .german, .polish, .celtic,
        .latin, .brazilian, .mexican, .african, .asian, .chinese, .world,
    ]

    /// Ülkeye bağlı olmayan türler.
    public static let general = allCases.filter { !ofCountries.contains($0) }

    public var title: String {
        switch self {
        case .turkishPop: tr("Türkçe pop")
        case .arabesk: tr("Arabesk ve fantezi")
        case .turkishFolk: tr("Türkü ve halk müziği")
        case .turkishClassical: tr("Türk sanat müziği")
        case .pop: tr("Pop")
        case .hits: tr("Hit şarkılar")
        case .slow: tr("Slow ve aşk şarkıları")
        case .nostalgia: tr("Nostalji")
        case .fifties: tr("1950 ve 60'lar")
        case .seventies: tr("1970'ler")
        case .eighties: tr("1980'ler")
        case .nineties: tr("1990'lar")
        case .twoThousands: tr("2000'ler")
        case .twentyTens: tr("2010'lar")
        case .rock: tr("Rock")
        case .metal: tr("Metal")
        case .punk: tr("Punk")
        case .indie: tr("Indie ve alternatif")
        case .rap: tr("Rap ve hip hop")
        case .rnb: tr("R&B ve soul")
        case .funk: tr("Funk")
        case .disco: tr("Disko")
        case .dance: tr("Dans ve parti")
        case .house: tr("House")
        case .techno: tr("Techno")
        case .trance: tr("Trance")
        case .electronic: tr("Elektronik")
        case .bass: tr("Drum and bass, dubstep")
        case .chill: tr("Chill")
        case .lounge: tr("Lounge ve kafe")
        case .lofi: tr("Lo-fi")
        case .relax: tr("Rahatlama ve uyku")
        case .ambient: tr("Ambient")
        case .summer: tr("Yaz (Summer)")
        case .latin: tr("Latin")
        case .reggaeton: tr("Reggaeton")
        case .reggae: tr("Reggae")
        case .jazz: tr("Jazz")
        case .blues: tr("Blues")
        case .country: tr("Country")
        case .folk: tr("Folk (dünya)")
        case .world: tr("Dünya müzikleri")
        case .arabic: tr("Arapça")
        case .kurdish: tr("Kürtçe")
        case .greek: tr("Yunan ve Rum müziği")
        case .indian: tr("Hint müziği")
        case .persian: tr("Fars müziği")
        case .azerbaijani: tr("Azeri")
        case .balkan: tr("Balkan")
        case .russian: tr("Rus müziği")
        case .bulgarian: tr("Bulgar müziği")
        case .romanian: tr("Romen müziği")
        case .serbian: tr("Sırp ve Boşnak müziği")
        case .albanian: tr("Arnavut müziği")
        case .georgian: tr("Gürcü müziği")
        case .armenian: tr("Ermeni müziği")
        case .ukrainian: tr("Ukrayna müziği")
        case .polish: tr("Polonya müziği")
        case .german: tr("Alman müziği")
        case .celtic: tr("İrlanda ve Kelt müziği")
        case .portuguese: tr("Portekiz müziği")
        case .brazilian: tr("Brezilya müziği")
        case .mexican: tr("Meksika müziği")
        case .jewish: tr("İbrani müziği")
        case .chinese: tr("Çin müziği")
        case .african: tr("Afrika")
        case .asian: tr("Kore ve Japon")
        case .flamenco: tr("Flamenko ve İspanyol")
        case .french: tr("Fransız şarkıları")
        case .italian: tr("İtalyan müziği")
        case .classical: tr("Klasik müzik")
        case .opera: tr("Opera")
        case .piano: tr("Piyano ve enstrümantal")
        case .soundtrack: tr("Film ve oyun müzikleri")
        case .gregorian: tr("Gregorian chant")
        case .islamic: tr("Dini ve ilahi")
        case .christian: tr("Hristiyan ve gospel")
        case .christmas: tr("Yılbaşı ve Noel")
        case .news: tr("Haber")
        case .talk: tr("Sohbet ve kültür")
        case .comedy: tr("Komedi")
        case .sport: tr("Spor")
        case .kids: tr("Çocuk")
        }
    }

    /// Bütün dünyada ararken listeye sorulan etiketler.
    var searchTags: [String] {
        switch self {
        case .turkishPop: ["turkish pop", "türkçe pop"]
        case .arabesk: ["arabesk"]
        case .turkishFolk: ["türkü", "turkish folk", "halk müziği"]
        case .turkishClassical: ["sanat müziği", "turkish classical"]
        case .pop: ["pop"]
        case .hits: ["top 40", "hits"]
        case .slow: ["slow", "romantic", "love songs"]
        case .nostalgia: ["oldies", "nostalji", "retro"]
        case .fifties: ["1950s", "1960s", "60s"]
        case .seventies: ["1970s", "70s"]
        case .eighties: ["1980s", "80s"]
        case .nineties: ["1990s", "90s"]
        case .twoThousands: ["2000s"]
        case .twentyTens: ["2010s"]
        case .rock: ["rock"]
        case .metal: ["metal"]
        case .punk: ["punk"]
        case .indie: ["indie", "alternative"]
        case .rap: ["hip hop", "rap"]
        case .rnb: ["rnb", "soul"]
        case .funk: ["funk"]
        case .disco: ["disco"]
        case .dance: ["dance", "party", "club"]
        case .house: ["house"]
        case .techno: ["techno"]
        case .trance: ["trance"]
        case .electronic: ["electronic", "edm"]
        case .bass: ["drum and bass", "dubstep"]
        case .chill: ["chill"]
        case .lounge: ["lounge", "bossa nova"]
        case .lofi: ["lofi", "lo-fi"]
        case .relax: ["relax", "meditation", "sleep"]
        case .ambient: ["ambient"]
        case .summer: ["summer", "beach", "ibiza"]
        case .latin: ["latin", "salsa", "bachata"]
        case .reggaeton: ["reggaeton"]
        case .reggae: ["reggae"]
        case .jazz: ["jazz"]
        case .blues: ["blues"]
        case .country: ["country"]
        case .folk: ["folk"]
        case .world: ["world music"]
        case .arabic: ["arabic"]
        case .kurdish: ["kurdish", "kürtçe"]
        case .greek: ["greek", "laika", "rebetiko"]
        case .indian: ["bollywood", "hindi", "indian"]
        case .persian: ["persian", "iranian"]
        case .azerbaijani: ["azerbaijan", "azeri"]
        case .balkan: ["balkan", "narodna"]
        case .russian: ["russian"]
        case .bulgarian: ["bulgarian", "chalga"]
        case .romanian: ["romanian", "manele"]
        case .serbian: ["serbian", "bosnian", "sevdah"]
        case .albanian: ["albanian", "shqip"]
        case .georgian: ["georgian"]
        case .armenian: ["armenian"]
        case .ukrainian: ["ukrainian"]
        case .polish: ["polish music", "disco polo"]
        case .german: ["schlager", "volksmusik"]
        case .celtic: ["celtic", "irish"]
        case .portuguese: ["fado", "portuguese music"]
        case .brazilian: ["mpb", "sertanejo", "samba"]
        case .mexican: ["mexican music", "regional mexican", "ranchera"]
        case .jewish: ["jewish", "hebrew", "israeli music"]
        case .chinese: ["chinese music", "mandarin", "cantopop"]
        case .african: ["african", "afrobeats"]
        case .asian: ["kpop", "jpop"]
        case .flamenco: ["flamenco", "spanish music"]
        case .french: ["chanson", "french music"]
        case .italian: ["italian music", "musica italiana"]
        case .classical: ["classical"]
        case .opera: ["opera"]
        case .piano: ["piano", "instrumental"]
        case .soundtrack: ["soundtrack", "video game music"]
        case .gregorian: ["gregorian", "chant", "choral"]
        case .islamic: ["islam", "quran"]
        case .christian: ["christian", "gospel"]
        case .christmas: ["christmas"]
        case .news: ["news", "haber"]
        case .talk: ["talk", "culture"]
        case .comedy: ["comedy"]
        case .sport: ["sport"]
        case .kids: ["kids", "children"]
        }
    }

    /// Radyosu az ve çoğu etiketsiz türler adından da aranır.
    var searchNames: [String] {
        switch self {
        case .gregorian: ["gregorian"]
        case .summer: ["summer", "beach"]
        case .turkishClassical: ["sanat müziği"]
        case .kurdish: ["kurd"]
        case .lofi: ["lofi"]
        default: []
        }
    }

    /// Aranan sözler. Yalnızca bütün sözcük olarak eşleşir, "pop" "popüler"i bulmaz.
    private var words: [String] {
        switch self {
        case .turkishPop: ["turkish pop", "türkçe pop", "türk pop"]
        case .arabesk: ["arabesk", "arabeks", "fantezi", "fantazi", "damar"]
        case .turkishFolk: ["türkü", "türküler", "halk müziği", "turkish folk", "thm", "bağlama", "oyun havası", "oyun havaları", "ankara havaları"]
        case .turkishClassical: ["sanat müziği", "tsm", "turkish classical", "fasıl"]
        case .pop: ["pop", "synthpop", "k pop", "kpop"]
        case .hits: ["top 40", "top40", "hits", "hit", "top hits", "charts", "top 100"]
        case .slow: ["slow", "romantic", "romantik", "love", "love songs", "aşk", "ballads", "soft rock"]
        case .nostalgia: ["nostalji", "nostaljik", "nostalgic", "nostalgia", "oldies", "retro", "45lik", "gold", "classic hits", "evergreen"]
        case .fifties: ["1950s", "1960s", "50s", "60s", "50ler", "60lar", "60 lar", "1950", "1960"]
        case .seventies: ["1970s", "70s", "70ler", "70 ler", "1970"]
        case .eighties: ["1980s", "80s", "80ler", "80 ler", "1980"]
        case .nineties: ["1990s", "90s", "90lar", "90 lar", "1990"]
        case .twoThousands: ["2000s", "00s", "2000ler", "2000 ler"]
        case .twentyTens: ["2010s", "10s", "2010lar"]
        case .rock: ["rock", "grunge", "new wave"]
        case .metal: ["metal", "heavy metal", "hard rock", "death metal", "black metal", "metalcore"]
        case .punk: ["punk", "punk rock", "hardcore punk"]
        case .indie: ["indie", "alternative", "alternatif", "indie rock"]
        case .rap: ["rap", "hip hop", "hiphop", "trap"]
        case .rnb: ["rnb", "r b", "soul", "motown", "urban"]
        case .funk: ["funk", "funky"]
        case .disco: ["disco", "disko", "italo disco", "nu disco", "eurodance"]
        case .dance: ["dance", "dans", "party", "parti", "club", "clubbing"]
        case .house: ["house", "deep house", "tech house", "progressive house"]
        case .techno: ["techno", "minimal", "hardstyle", "hardcore techno"]
        case .trance: ["trance", "psytrance", "goa"]
        case .electronic: ["electronic", "elektronik", "electronica", "edm", "electro", "idm"]
        case .bass: ["drum and bass", "drum bass", "dnb", "dubstep", "jungle", "breakbeat"]
        case .chill: ["chill", "chillout", "chill out", "chillhop", "downtempo"]
        case .lounge: ["lounge", "cafe", "kafe", "coffee", "bossa nova", "easy listening"]
        case .lofi: ["lofi", "lo fi"]
        case .relax: ["relax", "relaxing", "relaxation", "meditation", "meditasyon", "sleep", "uyku", "spa", "yoga", "new age", "nature sounds"]
        case .ambient: ["ambient", "space music"]
        case .summer: ["summer", "yaz", "beach", "ibiza", "tropical house"]
        case .latin: ["latin", "latino", "salsa", "bachata", "merengue", "cumbia", "latin pop"]
        case .reggaeton: ["reggaeton", "urbano"]
        case .reggae: ["reggae", "dancehall", "ska", "dub"]
        case .jazz: ["jazz", "caz", "smooth jazz", "swing", "bebop"]
        case .blues: ["blues", "blues rock"]
        case .country: ["country", "classic country", "bluegrass", "americana"]
        case .folk: ["folk", "folklore", "folk music"]
        case .world: ["world music", "world", "ethnic", "etnik"]
        case .arabic: ["arabic", "arab", "arapça"]
        case .kurdish: ["kurdish", "kürtçe", "kurdi", "kurdish songs"]
        case .greek: ["greek", "greek pop", "greek folk", "laika", "laiko", "rebetiko", "rembetiko", "rum", "rumca", "yunan"]
        case .indian: ["bollywood", "hindi", "indian", "desi", "tamil", "punjabi", "telugu", "malayalam", "hint"]
        case .persian: ["persian", "iranian", "farsi", "iran"]
        case .azerbaijani: ["azerbaijan", "azerbaijani", "azeri"]
        case .balkan: ["balkan", "narodna", "folk narodna", "turbo folk"]
        case .russian: ["russian", "russian music", "russian pop", "russian chanson"]
        case .bulgarian: ["bulgarian", "bulgarian music", "chalga", "bulgar"]
        case .romanian: ["romanian", "manele", "romanian music", "muzica populara", "populara"]
        case .serbian: ["serbian", "bosnian", "sevdah", "sevdalinke", "croatian"]
        case .albanian: ["albanian", "shqip", "muzike shqip"]
        case .georgian: ["georgian", "georgian music"]
        case .armenian: ["armenian", "armenian music"]
        case .ukrainian: ["ukrainian", "ukrainian music"]
        case .polish: ["polish music", "disco polo", "polskie", "polish"]
        case .german: ["schlager", "volksmusik", "german music", "deutschpop", "german"]
        case .celtic: ["celtic", "irish", "irish music", "scottish"]
        case .portuguese: ["fado", "portuguese music", "musica portuguesa"]
        case .brazilian: ["mpb", "sertanejo", "samba", "forro", "brazilian music", "musica brasileira"]
        case .mexican: ["mexican music", "regional mexican", "ranchera", "rancheras", "banda", "norteño", "grupera", "mariachi"]
        case .jewish: ["jewish", "hebrew", "israeli", "israeli music", "jewish music"]
        case .chinese: ["chinese music", "mandarin", "cantopop", "mandopop", "chinese"]
        case .african: ["african", "african music", "afrobeat", "afrobeats", "amapiano"]
        case .asian: ["kpop", "k pop", "korean", "jpop", "j pop", "japanese"]
        case .flamenco: ["flamenco", "spanish music", "musica española"]
        case .french: ["chanson", "chanson française", "french music", "french chanson"]
        case .italian: ["italian music", "musica italiana", "italian pop"]
        case .classical: ["classical", "classical music", "klasik müzik", "symphony", "baroque"]
        case .opera: ["opera"]
        case .piano: ["piano", "piyano", "instrumental", "enstrümantal", "guitar", "acoustic", "akustik"]
        case .soundtrack: ["soundtrack", "soundtracks", "film müziği", "movie", "video game music", "game music", "anime"]
        case .gregorian: ["gregorian", "gregorian chant", "gregoryen", "chant", "chants", "sacred music", "choral"]
        case .islamic: ["islamic", "islam", "islami", "dini", "ilahi", "kuran", "kur an", "quran", "diyanet"]
        case .christian: ["christian", "gospel", "catholic", "worship", "bible"]
        case .christmas: ["christmas", "xmas", "noel", "yılbaşı"]
        case .news: ["news", "haber", "haberler", "noticias"]
        case .talk: ["talk", "sohbet", "culture", "kültür", "cultural", "politics", "ekonomi", "business", "npr", "podcast"]
        case .comedy: ["comedy", "komedi", "humor", "mizah"]
        case .sport: ["sport", "sports", "spor", "football", "futbol", "deportes"]
        case .kids: ["kids", "children", "çocuk", "bebek", "disney"]
        }
    }

    /// Her söz öbeğinin türleri.
    private static let genresByPhrase: [String: [RadioGenre]] = {
        var found: [String: [RadioGenre]] = [:]
        for genre in allCases {
            for phrase in genre.words { found[tokens(phrase).joined(separator: " "), default: []].append(genre) }
        }
        return found
    }()

    private static func tokens(_ text: String) -> [String] {
        text.searchKey
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    public static func genres(name: String, tags: String) -> Set<RadioGenre> {
        var found = Set<RadioGenre>()
        // Etiketler ayrı ayrı bakılır, virgülün iki yanı tek söz sayılmaz.
        for part in [name] + tags.split(separator: ",").map(String.init) {
            let words = tokens(part)
            for start in words.indices {
                // En uzun söz öbeği üç sözcüktür.
                for end in start..<min(start + 3, words.count) {
                    found.formUnion(genresByPhrase[words[start...end].joined(separator: " ")] ?? [])
                }
            }
        }
        if found.contains(.turkishPop) { found.insert(.pop) }
        if !found.isDisjoint(with: [.metal, .punk]) { found.insert(.rock) }
        return found
    }
}

extension RadioStation {
    public var genres: Set<RadioGenre> { RadioGenre.genres(name: name, tags: tags ?? "") }
}

extension RadioGenre {
    /// Arabesk seçiliyken "arabesk, pop, türkü" diye tanıtılan karma radyolar çalmasın. Adı türü söyleyen radyo kalır.
    func unmixed(_ stations: [RadioStation]) -> [RadioStation] {
        let turkish: Set<RadioGenre> = [.turkishPop, .arabesk, .turkishFolk, .turkishClassical]
        guard turkish.contains(self) else { return stations }
        var others = turkish.union([.news, .talk, .sport, .islamic]).subtracting([self])
        if self != .turkishPop { others.insert(.pop) }
        let pure = stations.filter { station in
            let named = Self.genres(name: station.name, tags: "")
            return named.contains(self) || station.genres.isDisjoint(with: others)
        }
        // Az radyosu olan türde liste boşalmasın.
        return pure.count >= 5 ? pure : stations
    }
}
