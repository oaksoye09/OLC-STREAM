package com.olcayaksoy01.olcstream.core

/** Ana sayfanın görünümü. Satırların sırası ve gizlenenler hepsinde aynıdır. `phone`: iPhone yedeğindeki adı. */
enum class HomeDesign(val phone: String, val title: String, val note: String) {
    Standard("standart", "Standart", "Şimdiki görünüm"),
    Cover("kapak", "Kapak", "Büyük afiş, sayfa onun renginde"),
    Board("pano", "Pano", "Her raf renkli bir kutu"),
    Pages("sayfa", "Sayfa", "Her sayfada tek raf, büyük büyük"),
    Strip("serit", "Şerit", "İnce raflar, dokunduğun büyür");

    /** Zemini hep koyu olan tasarımlarda yazılar açık renk kalır. */
    val isDark get() = this == Cover || this == Pages || this == Strip
}

/** Pano'nun kutuları: büyük resim ve uzun kutu, üç renkli, geniş ve mor. Son satır eksikse kutular genişler. */
object BoardLayout {
    enum class Style { Picture, Plain, Green, Yellow, Pink, Indigo }

    class Line(val start: Int, val styles: List<Style>, val spans: List<Int>)

    private val pattern = listOf(
        listOf(Style.Picture, Style.Plain) to listOf(2, 1), listOf(Style.Green, Style.Yellow, Style.Pink) to listOf(1, 1, 1), listOf(Style.Plain, Style.Indigo) to listOf(2, 1))

    fun lines(count: Int): List<Line> = buildList {
        var start = 0
        while (start < count) {
            val (styles, spans) = pattern[size % pattern.size]
            val here = minOf(styles.size, count - start)
            add(Line(start, styles.take(here), if (here == styles.size) spans else if (here == 1) listOf(3) else listOf(2, 1)))
            start += here
        }
    }
}
