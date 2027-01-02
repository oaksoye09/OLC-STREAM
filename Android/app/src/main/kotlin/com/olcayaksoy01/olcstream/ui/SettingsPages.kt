package com.olcayaksoy01.olcstream.ui
import android.app.ActivityManager
import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.BuildConfig
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.AccountStatus
import com.olcayaksoy01.olcstream.core.Addon
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.quietly
import com.olcayaksoy01.olcstream.data.MANUAL_REFRESH
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.launch

/** Ayarların girişi. Bölümler ve sıraları iPhone'dakiyle aynıdır, yalnızca Android'de olanlar yakın oldukları yere eklenir. */
@Composable
fun SettingsScreen(app: OlcStreamApp, navigator: Navigator) {
    val accounts by app.library.accounts.collectAsStateWithLifecycle()
    val settings by app.library.settings.collectAsStateWithLifecycle()
    val profile by app.library.profile.collectAsStateWithLifecycle()
    val isTv = LocalIsTv.current
    val context = LocalContext.current
    fun open(page: Page): () -> Unit = { navigator.open(page) }
    var query by rememberSaveable { mutableStateOf("") }
    SettingsPage("Ayarlar", navigator) {
        OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth().leavesWithArrows(), label = { Text("Ayarlarda ara") }, singleLine = true, shape = CardShape)
        if (query.isNotBlank()) {
            val found = remember(query) { foundSettings(query, isTv) }
            if (found.isEmpty()) Hint("\"${query.trim()}\" için ayar bulunamadı.")
            for ((entry, topics) in found) FramedCard(onClick = open(entry.page)) {
                Column(Modifier.weight(1f)) {
                    Text(entry.title, fontSize = 16.sp)
                    if (topics.isNotEmpty()) Hint(topics.take(3).joinToString(", "))
                }
                Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            return@SettingsPage
        }
        ListTitle("Kaynaklar")
        CountRow("Hesaplar", accounts.count { !it.isAddon }, first = true, onClick = open(Page.Accounts))
        CountRow("Kategoriler", null, onClick = open(Page.Categories))
        CountRow("Profiller: ${profile.name}", null, onClick = open(Page.Profiles))
        CountRow("Çocuk modu", null, onClick = open(Page.ChildSettings))
        CountRow("Eklentiler", accounts.count { it.isAddon }, onClick = open(Page.Addons))

        ListTitle("İzleme")
        CountRow("Oynatıcı: ${settings.player.title}", null, onClick = open(Page.Players))
        CountRow("Oynatma ve Canlı TV", null, onClick = open(Page.PlayerSettings))
        CountRow("Saat ve hava durumu", null, onClick = open(Page.WeatherSettings))
        CountRow("Altyazı", null, onClick = open(Page.Subtitles))
        CountRow("Film bilgisi", null, onClick = open(Page.TitleSettings))
        CountRow("Listeler", null, onClick = open(Page.Lists))
        CountRow("Trakt", null, onClick = open(Page.Trakt))

        ListTitle("Kişiselleştirme")
        CountRow("Görünüm", null, onClick = open(Page.Appearance))
        CountRow("Ana sayfa", null, onClick = open(Page.HomeRows))
        if (!isTv) CountRow("Simge menüsü", null, onClick = open(Page.IconMenuPage))
        CountRow("Bildirimler", null, onClick = open(Page.Alerts))
        CountRow("Erişilebilirlik", null, onClick = open(Page.Accessibility))
        // iPhone'da olmayanlar bölümün sonunda durur.
        if (isTv) CountRow("Televizyon ve ekran koruyucu", null, onClick = open(Page.Television))
        else CountRow("Widget'lar", null, onClick = open(Page.Widgets))

        ListTitle("Uygulama")
        CountRow("Yedekle ve geri yükle", null, onClick = open(Page.Backup))
        HistoryRows(app)
        var asks by remember { mutableStateOf(false) }
        CountRow("İzleme geçmişini temizle", null) { asks = true }
        CountRow("Hakkında", null, onClick = open(Page.About))
        var resets by remember { mutableStateOf(false) }
        CountRow("Her şeyi sıfırla", null) { resets = true }
        if (asks) AlertDialog(
            { asks = false }, title = { Text("Geçmiş temizlensin mi?") }, text = { Text("Kaldığın yerler, izlendi işaretleri ve son izlenen kanallar silinir. Favorilerin kalır.") },
            confirmButton = { TextButton({ asks = false; app.library.clearHistory() }) { Text("Temizle") } }, dismissButton = { TextButton({ asks = false }) { Text("Vazgeç") } })
        if (resets) AlertDialog(
            { resets = false }, title = { Text("Her şey silinsin mi?") },
            text = { Text("Hesapların, favorilerin, izlediklerin ve bütün ayarların bu cihazdan silinir, geri alınamaz. Kaydettiğin yedek dosyaları kalır. Uygulama kapanır, açınca boş gelir.") },
            confirmButton = { TextButton({ (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).clearApplicationUserData() }) { Text("Her şeyi sil ve kapat", color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ resets = false }) { Text("Vazgeç") } })
    }
}

/** IPTV hesapları ve medya sunucuları. Eklentiler kendi sayfasındadır. */
@Composable
fun AccountsScreen(app: OlcStreamApp, navigator: Navigator) {
    val all by app.library.accounts.collectAsStateWithLifecycle()
    val problems by app.library.problems.collectAsStateWithLifecycle()
    val options by app.library.options.collectAsStateWithLifecycle()
    val accounts = all.filter { !it.isAddon }
    SettingsPage("Hesaplar", navigator) {
        for (account in accounts) FramedCard(onClick = { navigator.open(Page.AccountInfo(account.id)) }, first = account === accounts.first()) {
            Column(Modifier.weight(1f)) {
                Text(account.name, fontSize = 16.sp, fontWeight = FontWeight.Medium)
                val note = problems[account.id] ?: if (account.isHidden) "Gizli" else account.typeTitle
                Text(note, fontSize = 13.sp, color = if (account.id in problems) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
                val status by produceState<AccountStatus?>(null, account.id) { if (account.isXtream) value = quietly { app.library.status(account) } }
                status?.let { found ->
                    val end = found.expiresAt?.let { SimpleDateFormat("dd.MM.yyyy", Locale.forLanguageTag("tr")).format(Date(it * 1000)) }
                    Hint(listOfNotNull("Aktif", end?.let { "Bitiş $it" }, found.devices?.let { "Cihaz $it" }, found.delay?.let { "$it ms" }).joinToString(" · "))
                }
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        FramedCard(onClick = { navigator.open(Page.AddAccount()) }, first = accounts.isEmpty()) {
            Icon(Icons.Rounded.Add, null, tint = MaterialTheme.colorScheme.primary)
            Text("Hesap ekle", Modifier.weight(1f), fontSize = 16.sp)
        }
        if (accounts.size > 1) CountRow("IPTV karşılaştırması", null) { navigator.open(Page.Compare) }
        SwitchRow("Hesap girişinde kategori sor", options.asksCategories) { on -> app.library.updateOptions { it.copy(asksCategories = on) } }
        ListTitle("Yenileme")
        Choices("Listeleri yenile", listOf(0, 1, 2, 3, 4, 6, 8, 12, 24, MANUAL_REFRESH), options.refreshHours, { when (it) { 0 -> "Her açılışta"; 1 -> "Her saat"; 24 -> "Günde bir"; MANUAL_REFRESH -> "Elle"; else -> "$it saatte bir" } }) { value -> app.library.updateOptions { it.copy(refreshHours = value) } }
        Choices("Yayın akışını (EPG) yenile", listOf(0, 3, 6, 12, 24), options.guideHours, { if (it == 0) "Günde bir" else "$it saatte bir" }) { value -> app.library.updateOptions { it.copy(guideHours = value) } }
        if (all.isNotEmpty()) {
            val isRefreshing by app.library.isRefreshing.collectAsStateWithLifecycle()
            FramedCard(onClick = { app.library.refresh() }) {
                Column(Modifier.weight(1f)) {
                    Text(if (isRefreshing) "Listeler güncelleniyor" else "Şimdi güncelle", fontSize = 16.sp)
                    app.library.lastRefresh.let { if (it > 0) Hint("Son güncelleme: " + SimpleDateFormat("d MMMM HH:mm", Locale.forLanguageTag("tr")).format(Date(it))) }
                }
                if (isRefreshing) CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
            }
        }
        CountRow("DNS sunucusu", null) { navigator.open(Page.Connection) }
    }
}

@Composable
fun AddonsScreen(app: OlcStreamApp, navigator: Navigator) {
    val all by app.library.accounts.collectAsStateWithLifecycle()
    val problems by app.library.problems.collectAsStateWithLifecycle()
    val addons = all.filter { it.isAddon }
    val scope = rememberCoroutineScope()
    var address by remember { mutableStateOf("") }
    var isWorking by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var chosen by remember { mutableStateOf<String?>(null) }
    fun install() {
        if (isWorking || address.isBlank()) return
        isWorking = true; problem = null
        scope.launch {
            try { app.library.add(Addon.account(app.library.newId(), "", address.trim())); address = "" } catch (error: SourceException) { problem = error.message } finally { isWorking = false }
        }
    }
    SettingsPage("Eklentiler", navigator) {
        Hint("Film, dizi, kanal ve yayın veren Stremio eklentileri. Eklentinin manifest.json adresini yapıştır.")
        Field(address, { address = it }, "Eklenti adresi", KeyboardType.Uri, placeholder = "https://…/manifest.json") { install() }
        WorkButton("Eklentiyi kur", isWorking, address.isNotBlank()) { install() }
        problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        ListTitle("Kurulu eklentiler")
        if (addons.isEmpty()) Hint("Henüz kurulu eklenti yok.")
        for (addon in addons) FramedCard(onClick = { chosen = addon.id }) {
            Column(Modifier.weight(1f)) {
                Text(addon.name, fontSize = 16.sp, fontWeight = FontWeight.Medium)
                Text(problems[addon.id] ?: if (addon.isHidden) "Kapalı" else "Açık", fontSize = 13.sp, color = if (addon.id in problems) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Switch(!addon.isHidden, null)
        }
    }
    var deletes by remember { mutableStateOf(false) }
    val addon = addons.firstOrNull { it.id == chosen } ?: return
    val place = addons.indexOf(addon)
    if (deletes) AlertDialog(
        { deletes = false }, title = { Text("Eklenti silinsin mi?") }, text = { Text("${addon.name} ve listeleri kaldırılır.") },
        confirmButton = { TextButton({ deletes = false; chosen = null; app.library.remove(addon) }) { Text("Sil", color = MaterialTheme.colorScheme.error) } }, dismissButton = { TextButton({ deletes = false }) { Text("Vazgeç") } })
    else AlertDialog({ chosen = null }, title = { Text(addon.name) }, text = {
        Column {
            TextButton({ app.library.setHidden(addon, !addon.isHidden) }) { Text(if (addon.isHidden) "Aç" else "Kapat") }
            TextButton({ app.library.move(addon, -1) }, enabled = place > 0) { Text("Yukarı taşı") }
            TextButton({ app.library.move(addon, 1) }, enabled = place < addons.lastIndex) { Text("Aşağı taşı") }
            TextButton({ chosen = null; navigator.open(Page.AccountInfo(addon.id)) }) { Text("Bilgileri ve düzenle") }
            TextButton({ deletes = true }) { Text("Sil", color = MaterialTheme.colorScheme.error) }
        }
    }, confirmButton = { TextButton({ chosen = null }) { Text("Bitti") } })
}

@Composable
fun SubtitlesScreen(app: OlcStreamApp, navigator: Navigator) = SettingsPage("Altyazı", navigator) { SubtitleStyleOptions(app) }

@Composable
fun AccessibilityScreen(app: OlcStreamApp, navigator: Navigator) {
    val options by app.library.options.collectAsStateWithLifecycle()
    SettingsPage("Erişilebilirlik", navigator) {
        SwitchRow("Ekran okuyucu (TalkBack) açıkken oynatıcı düğmelerini hep göster", options.spokenControls) { on -> app.library.updateOptions { it.copy(spokenControls = on) } }
        Hint("Kapalıyken düğmeler ekran okuyucuda da birkaç saniye sonra gizlenir.")
    }
}

@Composable
fun AboutScreen(navigator: Navigator) = SettingsPage("Hakkında", navigator) {
    val links = LocalUriHandler.current
    FramedCard {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Olc Stream ${BuildConfig.VERSION_NAME}", fontWeight = FontWeight.Medium)
            Text("Geliştiren: 01cay", fontSize = 14.sp)
            Hint("Uygulama hiçbir kanal, sunucu veya hesap içermez.")
        }
    }
    ListTitle("Kaynaklar ve lisanslar")
    // TMDB'nin istediği açıklama, sözcükleri değiştirilmez.
    Hint("This product uses the TMDB API but is not endorsed or certified by TMDB.")
    for ((title, address) in sources) CountRow(title, null) {
        // Televizyonda tarayıcı olmayabilir.
        try { links.openUri(address) } catch (_: IllegalArgumentException) { } catch (_: android.content.ActivityNotFoundException) { }
    }
}

private val sources = listOf(
    "Film bilgisi: TMDB" to "https://www.themoviedb.org/", "Radyo listesi: Radio Browser" to "https://www.radio-browser.info/",
    "Spor: TheSportsDB" to "https://www.thesportsdb.com/", "Harita: OpenStreetMap (ODbL)" to "https://www.openstreetmap.org/copyright",
    "Hava: Open-Meteo (CC BY 4.0)" to "https://open-meteo.com/", "Fırtınalar: GDACS" to "https://www.gdacs.org/", "Hava: MET Norway (CC BY 4.0)" to "https://www.met.no/en",
    "Hava: OpenWeather" to "https://openweathermap.org/", "Hava: WeatherAPI.com" to "https://www.weatherapi.com/", "Hava: Pirate Weather" to "https://pirateweather.net/",
    "Hava: Tomorrow.io" to "https://www.tomorrow.io/", "Hava: Visual Crossing" to "https://www.visualcrossing.com/", "Hava: Weatherbit" to "https://www.weatherbit.io/",
    "Hava ölçümleri: NOAA Aviation Weather Center" to "https://aviationweather.gov/", "Ay görüntüleri: NASA" to "https://science.nasa.gov/svs/",
    "ExoPlayer, AndroidX Media3 (Apache 2.0)" to "https://github.com/androidx/media", "libVLC (LGPL 2.1)" to "https://code.videolan.org/videolan/vlc-android",
    "mpv (GPL)" to "https://mpv.io/", "FFmpeg (GPL 3)" to "https://ffmpeg.org/",
)
