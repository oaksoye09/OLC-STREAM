package com.olcayaksoy01.olcstream.data

import android.content.ComponentName
import android.content.pm.PackageManager
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.IconPace
import com.olcayaksoy01.olcstream.ui.iconPictures

/** Ana ekrandaki simge. Her simge manifestte ayrı bir girişdir, yalnızca seçileni açıktır. */
object AppIcon {
    enum class Group(val id: String, val title: String, val icons: List<Pair<String, String>>) {
        Art("sanat", "Sanat", listOf("ataturk" to "Atatürk", "fatih" to "Fatih Sultan Mehmet", "inci" to "İnci Küpeli Kız", "monalisa" to "Mona Lisa", "kaplumbaga" to "Kaplumbağa Terbiyecisi", "yildizli" to "Yıldızlı Gece", "vangogh" to "Van Gogh",
            "aycicek" to "Ayçiçekleri", "kargalar" to "Buğday Tarlası", "dalga" to "Büyük Dalga", "gundogumu" to "Gün Doğumu", "semsiye" to "Şemsiyeli Kadın", "ciglik" to "Çığlık", "opucuk" to "Öpücük").themes),
        Classic("klasik", "Klasik", listOf("ay" to "Ay", "gunes" to "Güneş", "yildizlar" to "Yıldızlar", "aydinlik" to "Aydınlık", "orman" to "Orman", "col" to "Çöl", "yelkenli" to "Yelkenli", "karli" to "Karlı köy").themes),
        Moons("ay", "Ay ve yıldız", listOf("ayplay" to "Ay play", "ayyildiz" to "Ay yıldız", "ayplaymor" to "Mor ay play", "ayyildizmor" to "Mor ay yıldız", "hilal" to "Hilal").themes),
        Views("manzara", "Manzaralar", listOf("kapadokya" to "Kapadokya", "bogaz" to "Boğaz", "kizkulesi" to "Kız Kulesi", "kutup" to "Kutup ışığı", "fener" to "Deniz feneri", "bahar" to "Bahar").themes),
        Sky("gokyuzu", "Gökyüzü renkleri", listOf("seftali" to "Şeftali", "alev" to "Alev", "gecemoru" to "Gece moru", "yagmurmavisi" to "Yağmur mavisi", "bulutgrisi" to "Bulut grisi", "gunisigi" to "Gün ışığı", "bulutsu" to "Bulutsu",
            "bulutsuisik" to "Bulutsu ışığı", "parlayangece" to "Parlayan gece", "kuzeymavisi" to "Kuzey mavisi").themes),
        Screen("ekran", "Ekran ve müzik", listOf("perde" to "Perde", "misir" to "Mısır", "retrotv" to "Eski TV", "neon" to "Neon", "uzay" to "Uzay", "plak" to "Plak").themes),
        Colors("renk", "Renkler", listOf("mor" to "Mor", "mavi" to "Mavi", "kirmizi" to "Kırmızı", "yesil" to "Yeşil", "turuncu" to "Turuncu", "pembe" to "Pembe", "altin" to "Altın", "turkuaz" to "Turkuaz", "lacivert" to "Lacivert",
            "bordo" to "Bordo", "lila" to "Lila", "gumus" to "Gümüş", "siyah" to "Siyah")),
    }

    /** Uygulama ekrandayken simge değişmez, bazı cihazlar açık uygulamayı kapatır. */
    @Volatile var isOpen = false

    private fun isOn(app: OlcStreamApp, icon: String) = when (app.packageManager.getComponentEnabledSetting(ComponentName(app.packageName, "com.olcayaksoy01.olcstream.simge.$icon"))) {
        PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> icon == "mor"
        PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
        else -> false
    }

    /** Ana ekranda şu an duran simge. */
    fun current(app: OlcStreamApp) = iconPictures.keys.firstOrNull { isOn(app, it) } ?: "mor"

    /** Uygulamadan çıkarken ve arkada yenilenirken: süresi dolduysa sıradaki simgeyi seçer, seçileni ana ekrana uygular. */
    fun settle(app: OlcStreamApp) {
        if (isOpen) return
        val library = app.library
        val now = System.currentTimeMillis()
        if (library.look.value.let { it.shufflesIcon && IconPace.isDue(it.iconHours, it.iconChangedAt, now) }) library.updateLook { look ->
            val all = Group.entries.filter { it.id !in look.skippedIcons }.flatMap { it.icons }.map { it.first }
            look.copy(icon = IconPace.next(look.iconMode, all, look.icon) ?: look.icon, iconChangedAt = now)
        }
        val chosen = library.look.value.shownIcon.takeIf { it in iconPictures } ?: "mor"
        val packages = app.packageManager
        fun name(icon: String) = ComponentName(app.packageName, "com.olcayaksoy01.olcstream.simge.$icon")
        fun isOn(icon: String) = isOn(app, icon)
        if (isOn(chosen)) return
        // Önce yenisi açılır, uygulama bir an bile ana ekransız kalmaz.
        packages.setComponentEnabledSetting(name(chosen), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
        for (icon in iconPictures.keys) if (icon != chosen && isOn(icon)) packages.setComponentEnabledSetting(name(icon), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
    }
}

private val List<Pair<String, String>>.themes get() = map { "tema_${it.first}" to it.second }
