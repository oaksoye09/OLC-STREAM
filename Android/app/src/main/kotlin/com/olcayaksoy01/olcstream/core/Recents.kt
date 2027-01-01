package com.olcayaksoy01.olcstream.core

/** Son izlenen kanallar seçilen süre dolunca kendiliğinden silinir. Süre her kanalın son izlendiği andan başlar. */
object Recents {
    /** Saat olarak seçenekler, iPhone'dakiyle aynı. En çok iki gün. */
    val hours = listOf(1, 3, 6, 12, 24, 48)
    fun title(hours: Int) = if (hours < 24) "$hours saat sonra" else "${hours / 24} gün sonra"

    /** Süresi dolmamış kanallar ve zamanları. Zamanı bilinmeyen ve şu an izlenen kanal `now` anında izlenmiş sayılır. */
    fun kept(channels: List<MediaItem>, times: Map<String, Long>, hours: Int, now: Long, playing: String? = null): Pair<List<MediaItem>, Map<String, Long>> {
        val known = channels.associate { it.id to if (it.id == playing) now else times[it.id] ?: now }
        val left = known.filterValues { now - it < hours * 3_600_000L }
        return channels.filter { it.id in left } to left
    }
}
