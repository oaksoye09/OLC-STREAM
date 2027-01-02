package com.olcayaksoy01.olcstream.core

import org.junit.Assert.assertEquals
import org.junit.Test

class PlainNameTest {
    @Test fun tags() {
        for ((name, plain) in listOf(
            "TR: Örnek Kanal FHD" to "Örnek Kanal", "|US| Sample One 4K" to "Sample One", "[TR] Örnek Film (2020) 1080p" to "Örnek Film (2020)",
            "TR | Örnek HD [HEVC]" to "Örnek", "TRT 4K" to "TRT 4K", "TRT 1 HD" to "TRT 1", "It" to "It", "CSI: Miami" to "CSI: Miami",
            "TR: HD" to "HD", "HD Spor" to "HD Spor", "Dune: Part Two" to "Dune: Part Two", "US Open" to "US Open")) assertEquals(name, plain, name.withoutTags())
    }

    /** Sonradan eklenen satırlar açılana kadar kapalıdır, iPhone'daki adlarıyla tanınır. */
    @Test fun rows() {
        assertEquals("Popular", HomeRow.fromPhone("populer"))
        assertEquals("Recents", HomeRow.fromPhone("sonKanal"))
        assertEquals(HomeRow.optional + "Popular" - "Wishes", HomeRow.closed(setOf("Popular"), setOf("Wishes")))
    }

    @Test fun keepsFilmsAboveSeries() {
        val rows = HomeRow.all(listOf("SeriesOfToday", "Genres", "MoviesOfToday", "NewestSeries"))
        assertEquals(listOf("MoviesOfToday", "SeriesOfToday", "Genres", "NewestMovies", "NewestSeries", "NewestEpisodes"), rows.take(6))
        assertEquals(HomeRow.entries.map { it.name }.toSet(), rows.toSet())
        assertEquals(listOf("MoviesOfToday", "SeriesOfToday"), HomeGroup.choices(rows).first())
        assertEquals(setOf("FavoriteTeams", "LiveToday", "PopularMatches"), HomeRow.matches.intersect(HomeRow.optional))
    }
}
