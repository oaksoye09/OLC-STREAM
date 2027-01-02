package com.olcayaksoy01.olcstream.core

import com.olcayaksoy01.olcstream.data.PlayOptions
import org.junit.Assert.assertEquals
import org.junit.Test

class RadioChoiceTest {
    private fun mixes(name: String) = TurkishMix.entries.filter { name in it }

    @Test fun findsTurkishMixes() {
        for ((name, mix) in listOf(
            "SlowTürk" to TurkishMix.Slow, "TURKUVAZ ROMANTİK" to TurkishMix.Slow, "RADYO 80" to TurkishMix.Eighties, "Radyo 2000" to TurkishMix.TwoThousands, "Pop90" to TurkishMix.Nineties, "Show 90’lar" to TurkishMix.Nineties,
            "Radyo 70" to TurkishMix.Seventies, "Pal Nostalji" to TurkishMix.Nostalgia, "JoyTürk Rock" to TurkishMix.Rock, "BEST RAP" to TurkishMix.Rap, "FENOMEN AKUSTIK" to TurkishMix.Acoustic)) assertEquals(name, listOf(mix), mixes(name))
        for (name in listOf("Radyo 90.5", "Rock FM", "Grapes FM", "Energy 2000", "Power Love")) assertEquals(name, emptyList<TurkishMix>(), mixes(name))
    }

    @Test fun namesMatchIphone() {
        assertEquals("twoThousands", RadioChoice.id(RadioGenre.TwoThousands))
        assertEquals("turkce:slow", RadioChoice.id(TurkishMix.Slow))
        assertEquals(TurkishMix.Slow.title, RadioChoice.title("turkce:slow"))
        assertEquals("TR: RADYOLAR", RadioChoice.title("TR: RADYOLAR"))
    }

    @Test fun readsIphoneBackup() {
        val options = PlayOptions().restored(mapOf("radyoKartListesi-ulke" to "ulke:TR", "radyoKartListesi-tur" to "", "radyoKartKarisik" to false))
        assertEquals(mapOf("ulke" to "ulke:TR"), options.radioLists)
        assertEquals(false, options.isShuffled(CardSection.Radio, isTv = true))
        // Radyonun sırası öteki sekmelerden ayrıdır, seçilmediyse onlarınkine uyar.
        assertEquals(true, PlayOptions(cardsShuffled = true).isShuffled(CardSection.Radio, isTv = false))
        assertEquals(false, PlayOptions(radioShuffled = true).isShuffled(CardSection.Movie, isTv = false))
    }
}
