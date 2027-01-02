package com.olcayaksoy01.olcstream.core

/** Türkiye'deki radyolardan Türkçe şarkı çalan alt türler. Etiketler yabancı şarkı çalanları da içerdiğinden yalnızca ada bakılır. */
enum class TurkishMix(val id: String, val title: String) {
    Slow("slow", tr("Türkçe slow")), Sixties("sixties", tr("Türkçe 60'lar")), Seventies("seventies", tr("Türkçe 70'ler")), Eighties("eighties", tr("Türkçe 80'ler")), Nineties("nineties", tr("Türkçe 90'lar")),
    TwoThousands("twoThousands", tr("Türkçe 2000'ler")), Nostalgia("nostalgia", tr("Türkçe nostalji")), Rock("rock", tr("Türkçe rock")), Rap("rap", tr("Türkçe rap")), Acoustic("acoustic", tr("Türkçe akustik"));

    operator fun contains(name: String): Boolean {
        val key = name.searchKey
        fun has(vararg parts: String) = parts.any { it in key }
        // "Radyo 90.5" frekanstır.
        fun hasYear(year: String) = Regex("(^|[^0-9.,])$year(?![0-9.,])").containsMatchIn(key)
        return when (this) {
            Slow -> has("slow", "romantik", "ask fm") && !has("lhoutte", "radyo slow time")
            // Adında yılı yazan radyo çok az, o yılları da çalan eski şarkı radyoları eklenir.
            Sixties -> hasYear("60") || has("altmislar", "45lik", "altin sark")
            Seventies -> hasYear("70") || has("yetmisler", "45lik", "altin sark", "dejavu")
            Eighties -> hasYear("80") || has("seksen", "45lik", "dejavu")
            Nineties -> hasYear("90")
            // Son ikisi 90'lar ve 2000'leri birlikte çalar. "Energy 2000" yabancı şarkı çalar.
            TwoThousands -> has("radyo 2000", "tum zamanlarin", "dejavu")
            Nostalgia -> has("nostalji", "45lik", "altin sark", "tum zamanlarin", "dejavu")
            Rock -> has("rock") && has("turk")
            Rap -> "rap" in key.split(Regex("[^\\p{L}\\p{N}]+"))
            Acoustic -> has("akustik")
        }
    }
}

/** Radyo sayfasının üstündeki kartlarda çalacak liste. Kimlikler iPhone'unkiyle aynıdır, boşsa bölümün kendi kartları gezilir. */
object RadioChoice {
    private const val COUNTRY = "ulke:"
    private const val TURKISH = "turkce:"

    fun id(country: RadioCountry) = COUNTRY + country.code
    fun id(mix: TurkishMix) = TURKISH + mix.id
    fun id(genre: RadioGenre) = genre.name.replaceFirstChar { it.lowercaseChar() }

    private fun mix(list: String) = TurkishMix.entries.firstOrNull { id(it) == list }
    private fun genre(list: String) = RadioGenre.entries.firstOrNull { id(it) == list }

    /** IPTV'de listenin kendisi kategorinin adıdır. */
    fun title(list: String) = if (list.startsWith(COUNTRY)) RadioCountry.name(list.removePrefix(COUNTRY)) else mix(list)?.title ?: genre(list)?.title ?: list

    /** En çok dinlenen başta, türde önce Türkiye. */
    suspend fun stations(list: String, directory: RadioDirectory = RadioDirectory()): List<RadioStation> {
        if (list.startsWith(COUNTRY)) return directory.country(list.removePrefix(COUNTRY))
        mix(list)?.let { mix -> return directory.country("TR").filter { it.name in mix } }
        return genre(list)?.let { directory.genre(it) }.orEmpty()
    }
}
