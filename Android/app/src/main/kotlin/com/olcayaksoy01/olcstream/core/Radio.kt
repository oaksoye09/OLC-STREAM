package com.olcayaksoy01.olcstream.core

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.decodeFromStream

@Serializable
data class RadioStation(val id: String, val name: String, val url: String, val logo: String? = null, val country: String = "", val tags: String? = null)

/** Radio Browser'ın herkese açık, anahtar istemeyen radyo listesi. */
class RadioDirectory(private val fetcher: Fetcher = Http) {
    suspend fun country(code: String) = search("countrycode=${code.encoded}", 1000)
    suspend fun named(name: String) = search("name=${name.encoded}", 100)
    suspend fun tagged(tag: String) = search("tag=${tag.encoded}", 300)

    /** Dünyada en çok dinlenenler. Büyük ülkeler listeyi doldurmasın diye her ülkeden en çok beş radyo alınır. */
    suspend fun worldwide(): List<RadioStation> {
        val counts = HashMap<String, Int>()
        return search("is_https=true", 1000).filter { counts.merge(it.country, 1, Int::plus)!! <= 5 }
    }

    /** En çok dinlenen başta. Aynı adlı radyolardan yalnızca en çok dinleneni kalır. */
    @OptIn(ExperimentalSerializationApi::class)
    private suspend fun search(filter: String, limit: Int): List<RadioStation> {
        var failure = SourceException("Radyo listesine ulaşılamadı.")
        // Gönüllülerin yürüttüğü sunucular. Yanıt vermeyen olursa sıradaki denenir.
        for (server in listOf("de1", "de2", "all")) {
            try {
                val records = fetcher.fetch("https://$server.api.radio-browser.info/json/stations/search?$filter&hidebroken=true&order=clickcount&reverse=true&limit=$limit") {
                    lenientJson.decodeFromStream<JsonElement>(it).objects()
                }
                val known = HashSet<String>()
                return records.mapNotNull { record ->
                    val name = record.text("name") ?: return@mapNotNull null
                    if (!known.add(name.searchKey)) return@mapNotNull null
                    RadioStation(
                        id = record.text("stationuuid") ?: return@mapNotNull null, name = name,
                        url = record.web("url_resolved") ?: record.web("url") ?: return@mapNotNull null,
                        logo = record.web("favicon"), country = record.text("countrycode").orEmpty(), tags = record.text("tags"),
                    )
                }
            } catch (error: SourceException) {
                failure = error
            } catch (_: SerializationException) {
            }
        }
        throw failure
    }
}
