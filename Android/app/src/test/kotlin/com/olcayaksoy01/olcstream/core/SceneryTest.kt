package com.olcayaksoy01.olcstream.core

import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class SceneryTest {
    private fun read(text: String) = lenientJson.parseToJsonElement(text) as JsonObject

    @Test fun commonsPhotoCarriesItsCredit() {
        val photos = ScenerySource.photos(read("""{"query":{"pages":{
            "1":{"title":"File:Lake_at_dawn.jpg","imageinfo":[{"thumburl":"https://u/1920px-Lake.jpg","width":6000,"height":4000,"extmetadata":{"Artist":{"value":"<a href=\"x\">Ada &amp; Can</a>"},"LicenseShortName":{"value":"CC BY-SA 4.0"}}}]},
            "2":{"title":"File:Dik.jpg","imageinfo":[{"thumburl":"https://u/d.jpg","width":3000,"height":4000}]},
            "3":{"title":"File:Silinmiş.jpg"}}}}"""))
        assertEquals(listOf(Scene("https://u/1920px-Lake.jpg", "Lake at dawn", "Ada & Can · CC BY-SA 4.0 · Wikimedia Commons", 6000, 4000)), photos)
    }

    @Test fun spaceSkipsHugeOriginals() {
        val scenes = ScenerySource.space(read("""{"collection":{"items":[{"data":[{"title":"Nebula"}],"links":[
            {"href":"http://n/orig.jpg","render":"image","width":9000,"height":5000},{"href":"http://n/large.jpg","render":"image","width":1920,"height":1080},{"href":"http://n/small.jpg","render":"image","width":640,"height":360}]}]}}"""))
        assertEquals("https://n/large.jpg", scenes.single().address)
    }
}
