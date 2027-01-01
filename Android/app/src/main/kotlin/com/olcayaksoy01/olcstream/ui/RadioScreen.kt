package com.olcayaksoy01.olcstream.ui
import android.content.Context
import android.media.AudioManager
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Clear
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Radio
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.CardPace
import com.olcayaksoy01.olcstream.core.CardSection
import com.olcayaksoy01.olcstream.core.RadioDirectory
import com.olcayaksoy01.olcstream.core.RadioStation
import com.olcayaksoy01.olcstream.core.SongWatch
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.searchKey
import com.olcayaksoy01.olcstream.player.RadioState
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first

private enum class RadioList(val title: String, val load: suspend RadioDirectory.() -> List<RadioStation>) {
    Favorites("Favoriler", { emptyList() }), Turkey("Türkiye", { country("TR") }), World("Dünya", { worldwide() }), Folk("Türkü", { country("TR").filter { station -> "${station.name} ${station.tags}".searchKey.let { "turku" in it || "halk" in it || "folk" in it } } }),
    Pop("Pop", { tagged("pop") }), Rock("Rock", { tagged("rock") }), Jazz("Caz", { tagged("jazz") }), Classical("Klasik", { tagged("classical") }),
    Dance("Dans", { tagged("dance") }), News("Haber", { tagged("news") }), Germany("Almanya", { country("DE") }), Azerbaijan("Azerbaycan", { country("AZ") }),
}

private val countries = HashMap<String, String>()

@Composable
fun RadioScreen(app: OlcStreamApp) {
    val favorites by app.library.favoriteStations.collectAsStateWithLifecycle()
    val playing by app.radio.state.collectAsStateWithLifecycle()
    var list by rememberSaveable { mutableStateOf(if (favorites.isEmpty()) RadioList.Turkey else RadioList.Favorites) }
    var query by rememberSaveable { mutableStateOf("") }
    val songs by app.songs.songs.collectAsStateWithLifecycle()
    val options by app.library.options.collectAsStateWithLifecycle()
    var attempts by remember { mutableIntStateOf(0) }
    var stations by remember { mutableStateOf<List<RadioStation>?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(list, query, attempts) {
        problem = null
        stations = null
        if (query.isBlank() && list == RadioList.Favorites) return@LaunchedEffect
        if (query.isNotBlank()) delay(400)
        try {
            val directory = RadioDirectory()
            stations = if (query.isBlank()) list.load(directory) else directory.named(query.trim())
        } catch (error: SourceException) {
            problem = error.message
        }
    }
    val shown = if (query.isBlank() && list == RadioList.Favorites) favorites else stations
    val first by rememberUpdatedState(app.radio.last ?: shown?.firstOrNull())
    LaunchedEffect(Unit) {
        // Hızla geçilen sekmede ve başka bir ses varken radyo açılmaz.
        delay(900)
        fun isQuiet() = app.radio.state.value.station == null && !app.playback.state.value.isOn && !(app.getSystemService(Context.AUDIO_SERVICE) as AudioManager).isMusicActive
        if (!app.library.options.value.radioStarts || !isQuiet()) return@LaunchedEffect
        val station = snapshotFlow { first }.filterNotNull().first()
        if (isQuiet()) app.radio.play(station, isAutomatic = true)
    }
    // Kendiliğinden başlayan radyo seçilen süre dolunca sıradakine geçer. Seçilen radyo çalmayı sürdürür.
    val pace = options.pace(CardSection.Radio)
    val queue by rememberUpdatedState(shown.orEmpty())
    LaunchedEffect(playing.station?.id, pace) {
        val station = app.radio.state.value.station ?: return@LaunchedEffect
        if (!app.radio.isAutomatic || pace == CardPace.OFF) return@LaunchedEffect
        val limit = CardPace.wait(pace, isEndless = false)
        val watch = SongWatch()
        var heard = 0
        var silent = 0
        while (true) {
            delay(1_000)
            val state = app.radio.state.value
            if (!app.radio.isAutomatic) return@LaunchedEffect
            if (state.isPlaying) { heard++; silent = 0 } else silent++
            // Açılmayan radyoda sekiz saniyeden çok beklenmez.
            if (state.hasFailed || silent >= (if (heard == 0) 8 else 60)) break
            if (state.isPlaying && (if (limit != null) heard >= limit else watch.isOver(state.song, heard))) break
        }
        val list = queue
        if (list.size > 1) app.radio.play(list[(list.indexOfFirst { it.id == station.id } + 1) % list.size], isAutomatic = true)
    }
    DisposableEffect(Unit) { onDispose { if (app.radio.isAutomatic) app.radio.stop() } }
    Column(Modifier.fillMaxSize()) {
        // Kumanda yazı kutusuna gelince klavye açılır, düğmeler onun üstünde kalırsa onlara gidilemez.
        val isTv = LocalIsTv.current
        TopBar("Radyo") { if (!isTv) { SleepButton(app); PaceButton(app, CardSection.Radio) } }
        // Yazı kutusu ağırdır ve sekmeye her gelişte kurulurdu. Televizyonda yerinde sade bir düğme durur, basınca kutuya dönüşür.
        var isTyping by rememberSaveable { mutableStateOf(false) }
        val box = remember { FocusRequester() }
        if (isTv && !isTyping && query.isEmpty()) Box(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp).tap(CardShape) { isTyping = true }.border(1.dp, MaterialTheme.colorScheme.outline, CardShape).height(56.dp).padding(horizontal = 16.dp), Alignment.CenterStart) {
            Text("Radyo ara", color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else OutlinedTextField(
            query, { query = it }, Modifier.fillMaxWidth().padding(horizontal = 16.dp).focusRequester(box).leavesWithArrows(), placeholder = { Text("Radyo ara") }, singleLine = true, shape = CardShape,
            trailingIcon = { if (query.isNotEmpty()) BarButton(Icons.Rounded.Clear, "Temizle") { query = "" } })
        if (isTv && isTyping) LaunchedEffect(Unit) { box.requestFocus() }
        LazyRow(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (isTv) item("sureler") { Row { SleepButton(app); PaceButton(app, CardSection.Radio) } }
            items(RadioList.entries) { FilterChip(it == list && query.isBlank(), { query = ""; list = it }, { Text(it.title) }, Modifier.tvFocus(ChipShape, first = it == list)) }
        }
        when {
            problem != null -> Notice(Icons.Rounded.Radio, "Radyolar gelmedi", problem, button = "Yeniden dene") { attempts++ }
            shown == null -> Box(Modifier.fillMaxSize(), Alignment.Center) { CircularProgressIndicator() }
            shown.isEmpty() -> Notice(Icons.Rounded.Radio, if (query.isBlank()) "Favori radyon yok" else "Sonuç yok", if (query.isBlank()) "Radyonun yanındaki yıldıza basınca buraya gelir." else null)
            else -> {
              val place = rememberLazyListState()
              val count = growing(shown.size, 2, isReturning = place.firstVisibleItemIndex > 0, key = list)
              LazyColumn(state = place, contentPadding = PaddingValues(start = 12.dp, end = 12.dp, top = 4.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(shown.subList(0, count), key = { it.id }) { station ->
                    val isFavorite = favorites.any { it.id == station.id }
                    if (options.songs) LaunchedEffect(station.id) { if (isTv) delay(1_500); app.songs.follow(station) }
                    FramedCard(isSelected = playing.station?.id == station.id, onLongClick = { app.library.toggleFavorite(station) }, onClick = { app.radio.play(station) }) {
                        ChannelLogo(station.logo, station.name)
                        Column(Modifier.weight(1f)) {
                            Text(station.name, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            val country = countries.getOrPut(station.country) { Locale("", station.country).getDisplayCountry(Locale.forLanguageTag("tr")) }
                            val song = songs[station.id]?.takeIf { options.songs }
                            Text(song ?: country, fontSize = 13.sp, color = if (song != null) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        if (LocalIsTv.current) { if (isFavorite) Icon(Icons.Rounded.Star, "Favori", tint = MaterialTheme.colorScheme.primary) }
                        else BarButton(
                            if (isFavorite) Icons.Rounded.Star else Icons.Rounded.StarBorder, if (isFavorite) "Favorilerden çıkar" else "Favorilere ekle",
                            tint = if (isFavorite) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant) { app.library.toggleFavorite(station) }
                    }
                }
            }
            }
        }
    }
}

/** Çalan radyo bütün sekmelerin altında durur. */
@Composable
fun RadioBar(app: OlcStreamApp, state: RadioState, endsAtBottom: Boolean) {
    val station = state.station ?: return
    Surface(color = MaterialTheme.colorScheme.surfaceContainerHigh) {
        Row(
            Modifier.fillMaxWidth().then(if (endsAtBottom) Modifier.navigationBarsPadding() else Modifier).padding(horizontal = 12.dp, vertical = 6.dp),
            Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            ChannelLogo(station.logo, station.name, 40.dp)
            Column(Modifier.weight(1f)) {
                Text(station.name, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    if (state.hasFailed) "Bu radyo şu an açılmıyor" else state.song ?: if (state.isLoading) "Bağlanıyor" else if (state.isPlaying) "Çalıyor" else "Durdu",
                    fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (state.isLoading) Busy()
            else BarButton(if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (state.isPlaying) "Durdur" else "Çal", onClick = app.radio::toggle)
            BarButton(Icons.Rounded.Close, "Radyoyu kapat", onClick = app.radio::stop)
        }
    }
}
