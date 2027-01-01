package com.olcayaksoy01.olcstream.core

import org.junit.Assert.assertEquals
import org.junit.Test

class RecentsTest {
    private val hour = 3_600_000L
    private val now = 100 * hour
    private fun channel(id: String) = MediaItem(id, "a", MediaKind.Live, id)

    @Test fun `süresi dolan kanal silinir, izlenen ve zamanı bilinmeyen kalır`() {
        val channels = listOf("yeni", "eski", "oynayan", "bilinmeyen").map(::channel)
        val times = mapOf("yeni" to now - 2 * hour, "eski" to now - 3 * hour, "oynayan" to now - 9 * hour, "silinmis" to now)
        val (left, kept) = Recents.kept(channels, times, 3, now, "oynayan")
        assertEquals(listOf("yeni", "oynayan", "bilinmeyen"), left.map { it.id })
        assertEquals(mapOf("yeni" to now - 2 * hour, "oynayan" to now, "bilinmeyen" to now), kept)
    }
}
