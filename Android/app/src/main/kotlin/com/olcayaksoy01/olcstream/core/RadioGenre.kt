package com.olcayaksoy01.olcstream.core

/** Radyo türleri. Radyonun adından ve listeye yazılmış etiketlerinden bulunur, bir radyo birden fazla türde olabilir. */
enum class RadioGenre(val title: String, internal val searchTags: List<String>, private val words: List<String>, internal val searchNames: List<String> = emptyList()) {
    TurkishPop("Türkçe pop", listOf("turkish pop", "türkçe pop"), listOf("turkish pop", "türkçe pop", "türk pop")),
    Arabesk("Arabesk ve fantezi", listOf("arabesk"), listOf("arabesk", "arabeks", "fantezi", "fantazi", "damar")),
    TurkishFolk("Türkü ve halk müziği", listOf("türkü", "turkish folk", "halk müziği"), listOf("türkü", "türküler", "halk müziği", "turkish folk", "thm", "bağlama", "oyun havası", "oyun havaları", "ankara havaları")),
    TurkishClassical("Türk sanat müziği", listOf("sanat müziği", "turkish classical"), listOf("sanat müziği", "tsm", "turkish classical", "fasıl"), listOf("sanat müziği")),
    Pop("Pop", listOf("pop"), listOf("pop", "synthpop", "k pop", "kpop")),
    Hits("Hit şarkılar", listOf("top 40", "hits"), listOf("top 40", "top40", "hits", "hit", "top hits", "charts", "top 100")),
    Slow("Slow ve aşk şarkıları", listOf("slow", "romantic", "love songs"), listOf("slow", "romantic", "romantik", "love", "love songs", "aşk", "ballads", "soft rock")),
    Nostalgia("Nostalji", listOf("oldies", "nostalji", "retro"), listOf("nostalji", "nostaljik", "nostalgic", "nostalgia", "oldies", "retro", "45lik", "gold", "classic hits", "evergreen")),
    Fifties("1950 ve 60'lar", listOf("1950s", "1960s", "60s"), listOf("1950s", "1960s", "50s", "60s", "50ler", "60lar", "60 lar", "1950", "1960")),
    Seventies("1970'ler", listOf("1970s", "70s"), listOf("1970s", "70s", "70ler", "70 ler", "1970")),
    Eighties("1980'ler", listOf("1980s", "80s"), listOf("1980s", "80s", "80ler", "80 ler", "1980")),
    Nineties("1990'lar", listOf("1990s", "90s"), listOf("1990s", "90s", "90lar", "90 lar", "1990")),
    TwoThousands("2000'ler", listOf("2000s"), listOf("2000s", "00s", "2000ler", "2000 ler")),
    TwentyTens("2010'lar", listOf("2010s"), listOf("2010s", "10s", "2010lar")),
    Rock("Rock", listOf("rock"), listOf("rock", "grunge", "new wave")),
    Metal("Metal", listOf("metal"), listOf("metal", "heavy metal", "hard rock", "death metal", "black metal", "metalcore")),
    Punk("Punk", listOf("punk"), listOf("punk", "punk rock", "hardcore punk")),
    Indie("Indie ve alternatif", listOf("indie", "alternative"), listOf("indie", "alternative", "alternatif", "indie rock")),
    Rap("Rap ve hip hop", listOf("hip hop", "rap"), listOf("rap", "hip hop", "hiphop", "trap")),
    Rnb("R&B ve soul", listOf("rnb", "soul"), listOf("rnb", "r b", "soul", "motown", "urban")),
    Funk("Funk", listOf("funk"), listOf("funk", "funky")),
    Disco("Disko", listOf("disco"), listOf("disco", "disko", "italo disco", "nu disco", "eurodance")),
    Dance("Dans ve parti", listOf("dance", "party", "club"), listOf("dance", "dans", "party", "parti", "club", "clubbing")),
    House("House", listOf("house"), listOf("house", "deep house", "tech house", "progressive house")),
    Techno("Techno", listOf("techno"), listOf("techno", "minimal", "hardstyle", "hardcore techno")),
    Trance("Trance", listOf("trance"), listOf("trance", "psytrance", "goa")),
    Electronic("Elektronik", listOf("electronic", "edm"), listOf("electronic", "elektronik", "electronica", "edm", "electro", "idm")),
    Bass("Drum and bass, dubstep", listOf("drum and bass", "dubstep"), listOf("drum and bass", "drum bass", "dnb", "dubstep", "jungle", "breakbeat")),
    Chill("Chill", listOf("chill"), listOf("chill", "chillout", "chill out", "chillhop", "downtempo")),
    Lounge("Lounge ve kafe", listOf("lounge", "bossa nova"), listOf("lounge", "cafe", "kafe", "coffee", "bossa nova", "easy listening")),
    Lofi("Lo-fi", listOf("lofi", "lo-fi"), listOf("lofi", "lo fi"), listOf("lofi")),
    Relax("Rahatlama ve uyku", listOf("relax", "meditation", "sleep"), listOf("relax", "relaxing", "relaxation", "meditation", "meditasyon", "sleep", "uyku", "spa", "yoga", "new age", "nature sounds")),
    Ambient("Ambient", listOf("ambient"), listOf("ambient", "space music")),
    Summer("Yaz (Summer)", listOf("summer", "beach", "ibiza"), listOf("summer", "yaz", "beach", "ibiza", "tropical house"), listOf("summer", "beach")),
    Latin("Latin", listOf("latin", "salsa", "bachata"), listOf("latin", "latino", "salsa", "bachata", "merengue", "cumbia", "latin pop")),
    Reggaeton("Reggaeton", listOf("reggaeton"), listOf("reggaeton", "urbano")),
    Reggae("Reggae", listOf("reggae"), listOf("reggae", "dancehall", "ska", "dub")),
    Jazz("Jazz", listOf("jazz"), listOf("jazz", "caz", "smooth jazz", "swing", "bebop")),
    Blues("Blues", listOf("blues"), listOf("blues", "blues rock")),
    Country("Country", listOf("country"), listOf("country", "classic country", "bluegrass", "americana")),
    Folk("Folk (dünya)", listOf("folk"), listOf("folk", "folklore", "folk music")),
    World("Dünya müzikleri", listOf("world music"), listOf("world music", "world", "ethnic", "etnik")),
    Arabic("Arapça", listOf("arabic"), listOf("arabic", "arab", "arapça")),
    Kurdish("Kürtçe", listOf("kurdish", "kürtçe"), listOf("kurdish", "kürtçe", "kurdi", "kurdish songs"), listOf("kurd")),
    Greek("Yunan ve Rum müziği", listOf("greek", "laika", "rebetiko"), listOf("greek", "greek pop", "greek folk", "laika", "laiko", "rebetiko", "rembetiko", "rum", "rumca", "yunan")),
    Indian("Hint müziği", listOf("bollywood", "hindi", "indian"), listOf("bollywood", "hindi", "indian", "desi", "tamil", "punjabi", "telugu", "malayalam", "hint")),
    Persian("Fars müziği", listOf("persian", "iranian"), listOf("persian", "iranian", "farsi", "iran")),
    Azerbaijani("Azeri", listOf("azerbaijan", "azeri"), listOf("azerbaijan", "azerbaijani", "azeri")),
    Balkan("Balkan", listOf("balkan", "narodna"), listOf("balkan", "narodna", "folk narodna", "turbo folk")),
    Russian("Rus müziği", listOf("russian"), listOf("russian", "russian music", "russian pop", "russian chanson")),
    African("Afrika", listOf("african", "afrobeats"), listOf("african", "african music", "afrobeat", "afrobeats", "amapiano")),
    Bulgarian("Bulgar müziği", listOf("bulgarian", "chalga"), listOf("bulgarian", "bulgarian music", "chalga", "bulgar")),
    Romanian("Romen müziği", listOf("romanian", "manele"), listOf("romanian", "manele", "romanian music", "muzica populara", "populara")),
    Serbian("Sırp ve Boşnak müziği", listOf("serbian", "bosnian", "sevdah"), listOf("serbian", "bosnian", "sevdah", "sevdalinke", "croatian")),
    Albanian("Arnavut müziği", listOf("albanian", "shqip"), listOf("albanian", "shqip", "muzike shqip")),
    Georgian("Gürcü müziği", listOf("georgian"), listOf("georgian", "georgian music")),
    Armenian("Ermeni müziği", listOf("armenian"), listOf("armenian", "armenian music")),
    Ukrainian("Ukrayna müziği", listOf("ukrainian"), listOf("ukrainian", "ukrainian music")),
    Polish("Polonya müziği", listOf("polish music", "disco polo"), listOf("polish music", "disco polo", "polskie", "polish")),
    German("Alman müziği", listOf("schlager", "volksmusik"), listOf("schlager", "volksmusik", "german music", "deutschpop", "german")),
    Celtic("İrlanda ve Kelt müziği", listOf("celtic", "irish"), listOf("celtic", "irish", "irish music", "scottish")),
    Portuguese("Portekiz müziği", listOf("fado", "portuguese music"), listOf("fado", "portuguese music", "musica portuguesa")),
    Brazilian("Brezilya müziği", listOf("mpb", "sertanejo", "samba"), listOf("mpb", "sertanejo", "samba", "forro", "brazilian music", "musica brasileira")),
    Mexican("Meksika müziği", listOf("mexican music", "regional mexican", "ranchera"), listOf("mexican music", "regional mexican", "ranchera", "rancheras", "banda", "norteño", "grupera", "mariachi")),
    Jewish("İbrani müziği", listOf("jewish", "hebrew", "israeli music"), listOf("jewish", "hebrew", "israeli", "israeli music", "jewish music")),
    Chinese("Çin müziği", listOf("chinese music", "mandarin", "cantopop"), listOf("chinese music", "mandarin", "cantopop", "mandopop", "chinese")),
    Asian("Kore ve Japon", listOf("kpop", "jpop"), listOf("kpop", "k pop", "korean", "jpop", "j pop", "japanese")),
    Flamenco("Flamenko ve İspanyol", listOf("flamenco", "spanish music"), listOf("flamenco", "spanish music", "musica española")),
    French("Fransız şarkıları", listOf("chanson", "french music"), listOf("chanson", "chanson française", "french music", "french chanson")),
    Italian("İtalyan müziği", listOf("italian music", "musica italiana"), listOf("italian music", "musica italiana", "italian pop")),
    Classical("Klasik müzik", listOf("classical"), listOf("classical", "classical music", "klasik müzik", "symphony", "baroque")),
    Opera("Opera", listOf("opera"), listOf("opera")),
    Piano("Piyano ve enstrümantal", listOf("piano", "instrumental"), listOf("piano", "piyano", "instrumental", "enstrümantal", "guitar", "acoustic", "akustik")),
    Soundtrack("Film ve oyun müzikleri", listOf("soundtrack", "video game music"), listOf("soundtrack", "soundtracks", "film müziği", "movie", "video game music", "game music", "anime")),
    Gregorian("Gregorian chant", listOf("gregorian", "chant", "choral"), listOf("gregorian", "gregorian chant", "gregoryen", "chant", "chants", "sacred music", "choral"), listOf("gregorian")),
    Islamic("Dini ve ilahi", listOf("islam", "quran"), listOf("islamic", "islam", "islami", "dini", "ilahi", "kuran", "kur an", "quran", "diyanet")),
    Christian("Hristiyan ve gospel", listOf("christian", "gospel"), listOf("christian", "gospel", "catholic", "worship", "bible")),
    Christmas("Yılbaşı ve Noel", listOf("christmas"), listOf("christmas", "xmas", "noel", "yılbaşı")),
    News("Haber", listOf("news", "haber"), listOf("news", "haber", "haberler", "noticias")),
    Talk("Sohbet ve kültür", listOf("talk", "culture"), listOf("talk", "sohbet", "culture", "kültür", "cultural", "politics", "ekonomi", "business", "npr", "podcast")),
    Comedy("Komedi", listOf("comedy"), listOf("comedy", "komedi", "humor", "mizah")),
    Sport("Spor", listOf("sport"), listOf("sport", "sports", "spor", "football", "futbol", "deportes")),
    Kids("Çocuk", listOf("kids", "children"), listOf("kids", "children", "çocuk", "bebek", "disney"));

    /** Arabesk seçiliyken "arabesk, pop, türkü" diye tanıtılan karma radyolar çalmasın. Adı türü söyleyen radyo kalır. */
    internal fun unmixed(stations: List<RadioStation>): List<RadioStation> {
        val turkish = setOf(TurkishPop, Arabesk, TurkishFolk, TurkishClassical)
        if (this !in turkish) return stations
        val others = turkish + setOf(News, Talk, Sport, Islamic) + (if (this != TurkishPop) setOf(Pop) else emptySet()) - this
        val pure = stations.filter { this in of(it.name, "") || it.genres.none(others::contains) }
        // Az radyosu olan türde liste boşalmasın.
        return if (pure.size >= 5) pure else stations
    }

    companion object {
        /** Bir ülkenin ya da halkın müziği. Listede kendi başlığı altında durur. */
        val ofCountries = listOf(TurkishPop, Arabesk, TurkishFolk, TurkishClassical, Kurdish, Azerbaijani, Greek, Bulgarian, Russian, Ukrainian, Romanian, Balkan, Serbian, Albanian, Georgian, Armenian, Arabic, Persian, Indian, Jewish, Italian, French, Flamenco, Portuguese, German, Polish, Celtic, Latin, Brazilian, Mexican, African, Asian, Chinese, World)
        /** Ülkeye bağlı olmayan türler. */
        val general = entries - ofCountries.toSet()

        private fun tokens(text: String) = text.searchKey.replace("'", "").replace("’", "").split(separators).filter { it.isNotEmpty() }
        private val separators = Regex("[^\\p{L}\\p{N}]+")

        /** Her söz öbeğinin türleri. */
        private val byPhrase: Map<String, List<RadioGenre>> by lazy {
            val found = HashMap<String, MutableList<RadioGenre>>()
            for (genre in entries) for (phrase in genre.words) found.getOrPut(tokens(phrase).joinToString(" ")) { ArrayList() }.add(genre)
            found
        }

        /** Yalnızca bütün sözcük eşleşir, "pop" "popüler"i bulmaz. */
        fun of(name: String, tags: String): Set<RadioGenre> {
            val found = HashSet<RadioGenre>()
            // Etiketler ayrı ayrı bakılır, virgülün iki yanı tek söz sayılmaz.
            for (part in listOf(name) + tags.split(',')) {
                val words = tokens(part)
                // En uzun söz öbeği üç sözcüktür.
                for (start in words.indices) for (end in start + 1..minOf(start + 3, words.size)) byPhrase[words.subList(start, end).joinToString(" ")]?.let(found::addAll)
            }
            if (TurkishPop in found) found += Pop
            if (Metal in found || Punk in found) found += Rock
            return found
        }
    }
}

val RadioStation.genres: Set<RadioGenre> get() = RadioGenre.of(name, tags.orEmpty())
