package com.olcayaksoy01.olcstream.core

import kotlin.random.Random
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** Ekran koruyucudaki tek resim. `credit`: çekenin adı ve lisans, resmin altında yazar. */
@Serializable
data class Scene(val address: String, val title: String, val credit: String, val width: Int, val height: Int) {
    /** Ekranı kesilmeden doldurmaya yakın. */
    val isWide get() = width * 10 >= height * 14
}

/** Resimlerin geldiği yerler. Hepsi herkese açık ve ücretsizdir, hesap ve anahtar istemez. */
enum class ScenerySource(val title: String) {
    Landscapes("Dünyadan manzaralar"), Flowers("Çiçekler"), Birds("Kuşlar"), Space("Uzay (NASA)"), Paintings("Müze tabloları");

    /** O günün resimleri. Gün değişince başka resimler gelir. */
    suspend fun scenes(fetcher: Fetcher, day: Long): List<Scene> {
        val random = Random(day * 31 + ordinal)
        return when (this) {
            Landscapes -> commons(fetcher, "Featured pictures of landscapes", random)
            Flowers -> commons(fetcher, "Featured pictures of flowers", random)
            Birds -> commons(fetcher, "Featured pictures of birds", random)
            Space -> space(fetcher.jsonObject(address("https://images-api.nasa.gov/search", "q" to SKIES[random.nextInt(SKIES.size)], "media_type" to "image", "page_size" to 100)))
            Paintings -> paintings(fetcher.jsonObject(address("https://openaccess-api.clevelandart.org/api/artworks/", "cc0" to 1, "has_image" to 1, "type" to "Painting", "q" to "landscape", "limit" to 60, "skip" to random.nextInt(8) * 50, "fields" to "title,creators,images")))
        }.shuffled(random).take(EACH)
    }

    /** Önce yalnızca adlar, sonra seçilenlerin bilgileri istenir: günde iki küçük sorgu. */
    private suspend fun commons(fetcher: Fetcher, category: String, random: Random): List<Scene> {
        val headers = mapOf("User-Agent" to "${Http.USER_AGENT} (Android)")
        val names = fetcher.jsonObject(address(COMMONS, "action" to "query", "format" to "json", "list" to "categorymembers", "cmtype" to "file", "cmlimit" to 500, "cmtitle" to "Category:$category"), headers)
            .child("query")?.get("categorymembers").objects().mapNotNull { it.text("title") }
        if (names.isEmpty()) return emptyList()
        return photos(fetcher.jsonObject(address(COMMONS, "action" to "query", "format" to "json", "prop" to "imageinfo", "iiprop" to "url|size|extmetadata", "iiurlwidth" to 1920,
            "iiextmetadatafilter" to "Artist|LicenseShortName", "titles" to names.shuffled(random).take(40).joinToString("|")), headers))
    }

    companion object {
        private const val EACH = 15
        private const val COMMONS = "https://commons.wikimedia.org/w/api.php"
        private val SKIES = listOf("nebula", "spiral galaxy", "star cluster", "earth from space station", "saturn cassini", "jupiter juno", "hubble galaxy", "webb telescope nebula", "aurora space station", "mars landscape")

        internal fun photos(root: JsonObject) = root.child("query")?.child("pages")?.values.orEmpty().mapNotNull { page ->
            val record = page as? JsonObject ?: return@mapNotNull null
            val info = record["imageinfo"].objects().firstOrNull() ?: return@mapNotNull null
            val about = info.child("extmetadata")
            scene(info.text("thumburl") ?: return@mapNotNull null, record.text("title").orEmpty().removePrefix("File:").substringBeforeLast('.').replace('_', ' '),
                listOfNotNull(about?.child("Artist")?.text("value")?.plain(), about?.child("LicenseShortName")?.text("value"), "Wikimedia Commons").joinToString(" · "), info.integer("width"), info.integer("height"), 1600)
        }

        internal fun space(root: JsonObject) = root.child("collection")?.get("items").objects().mapNotNull { item ->
            // Özgün dosya onlarca megabayt olabilir, televizyona yetenlerin en büyüğü alınır.
            val link = item["links"].objects().filter { it.text("render") == "image" && (it.integer("width") ?: 0) in 1200..2600 }.maxByOrNull { it.integer("width") ?: 0 } ?: return@mapNotNull null
            scene(link.text("href") ?: return@mapNotNull null, item["data"].objects().firstOrNull()?.text("title").orEmpty(), "NASA", link.integer("width"), link.integer("height"), 1200)
        }

        internal fun paintings(root: JsonObject) = root["data"].objects().mapNotNull { work ->
            val picture = work.child("images")?.child("print") ?: return@mapNotNull null
            scene(picture.text("url") ?: return@mapNotNull null, work.text("title").orEmpty(),
                listOfNotNull(work["creators"].objects().firstOrNull()?.text("description")?.substringBefore(" ("), "Cleveland Museum of Art").joinToString(" · "), picture.integer("width"), picture.integer("height"), 1200)
        }

        private fun scene(address: String, title: String, credit: String, width: Long?, height: Long?, least: Int): Scene? {
            if (width == null || height == null || width < least || height <= 0) return null
            return Scene(address.replace("http://", "https://"), title.trim().take(90), credit, width.toInt(), height.toInt()).takeIf { it.isWide && width < height * 3 }
        }

        private fun String.plain() = replace(Regex("<[^>]*>"), " ").replace("&amp;", "&").replace("&quot;", "\"").replace("&#39;", "'").replace(Regex("\\s+"), " ").trim().take(60).ifEmpty { null }
    }
}

