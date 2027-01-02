package com.olcayaksoy01.olcstream.core

/** Ana sayfanın görünümü. Satırların sırası ve gizlenenler hepsinde aynıdır. `phone`: iPhone yedeğindeki adı. */
enum class HomeDesign(val phone: String, val title: String, val note: String) {
    Standard("standart", "Standart", "Şimdiki görünüm"),
    Cover("kapak", "Kapak", "Büyük afiş, sayfa onun renginde"),
    Board("pano", "Pano", "Her raf renkli bir kutu"),
    Pages("sayfa", "Sayfa", "Her sayfada tek raf, büyük büyük"),
    Strip("serit", "Şerit", "İnce raflar, dokunduğun büyür");

    /** Kapak, Sayfa ve Şerit hep koyu, Pano hep açık renktir. Boşsa temaya uyar. */
    val isDark: Boolean? get() = when (this) { Standard -> null; Board -> false; else -> true }
}

/** Pano'nun satırları: geniş kutu tek başına durur, ötekiler yan yana. Yanına kutu gelmeyen genişler, boşluk kalmaz. */
object BoardLayout {
    /** `wide`: kutular geniş mi, `most`: yan yana en çok kaç kutu. Her satırda kutuların sıra numaraları. */
    fun lines(wide: List<Boolean>, most: Int): List<List<Int>> = buildList {
        var waiting = emptyList<Int>()
        fun close() { if (waiting.isNotEmpty()) add(waiting); waiting = emptyList() }
        wide.forEachIndexed { index, isWide ->
            if (isWide) { close(); add(listOf(index)) } else { waiting = waiting + index; if (waiting.size == most) close() }
        }
        close()
    }
}
