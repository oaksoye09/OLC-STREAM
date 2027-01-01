package com.olcayaksoy01.olcstream.ui
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImage
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.MatchCenter
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.SportsKind
import com.olcayaksoy01.olcstream.core.SportsLeague
import com.olcayaksoy01.olcstream.core.SportsMatch
import com.olcayaksoy01.olcstream.core.SportsMatch.State
import com.olcayaksoy01.olcstream.core.SportsTeam
import com.olcayaksoy01.olcstream.core.now
import com.olcayaksoy01.olcstream.core.quietly
import com.olcayaksoy01.olcstream.core.whole
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.delay

private val turkish = Locale.forLanguageTag("tr")
private val clock = DateTimeFormatter.ofPattern("HH:mm")
private fun Long.local() = Instant.ofEpochSecond(this).atZone(ZoneId.systemDefault())
internal fun SportsMatch.dayTitle(): String = start.local().toLocalDate().let {
    when (it) { LocalDate.now() -> "Bugün"; LocalDate.now().plusDays(1) -> "Yarın"; LocalDate.now().minusDays(1) -> "Dün"; else -> it.format(DateTimeFormatter.ofPattern("d MMMM EEEE", turkish)) }
}
internal fun SportsMatch.clockText(): String = if (hasClock) start.local().format(clock) else "Saati belli değil"

@Composable
private fun Small(text: String, modifier: Modifier = Modifier, color: androidx.compose.ui.graphics.Color = MaterialTheme.colorScheme.onSurfaceVariant) = Text(text, modifier, color, fontSize = 13.sp, lineHeight = 18.sp)

@Composable
private fun SportsPageFrame(title: String, navigator: Navigator, actions: @Composable () -> Unit = {}, content: LazyListScope.() -> Unit) = Column(Modifier.fillMaxSize()) {
    TopBar(title, navigator::back) { actions() }
    LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(8.dp), content = content)
}

@Composable
private fun Badge(url: String?, size: Int = 28) = AsyncImage(url?.let { "$it/small" }, null, Modifier.size(size.dp), contentScale = ContentScale.Fit)

@Composable
private fun MatchRow(match: SportsMatch, channel: String?, first: Boolean = false, onClick: () -> Unit) = FramedCard(onClick = onClick, first = first) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val state = match.state()
        Row {
            Small("${match.league} · ${match.dayTitle()}", Modifier.weight(1f))
            when (state) {
                State.Playing -> Small("Sürüyor", color = MaterialTheme.colorScheme.error)
                State.Postponed -> Small("Ertelendi")
                State.Finished -> Small("Bitti")
                State.Waiting -> {}
            }
        }
        if (!match.hasSides) Row { Text(match.title, Modifier.weight(1f), fontWeight = FontWeight.Medium); Text(match.clockText()) }
        else Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(match.home.name, Modifier.weight(1f), textAlign = TextAlign.End, maxLines = 2, overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.Medium)
            Badge(match.home.badge)
            Text(if (state == State.Waiting || match.score == null) match.clockText() else match.score!!, fontWeight = FontWeight.Bold)
            Badge(match.away.badge)
            Text(match.away.name, Modifier.weight(1f), maxLines = 2, overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.Medium)
        }
        if (channel != null && state != State.Finished) Small(channel, color = MaterialTheme.colorScheme.primary)
    }
}

/** "Spor radarı": favori takımların ve seçili liglerin maçları, hangi kanalda oldukları. */
@Composable
fun SportsScreen(app: OlcStreamApp, navigator: Navigator) {
    val state by app.sports.state.collectAsStateWithLifecycle()
    val live by app.library.catalog(MediaKind.Live).collectAsStateWithLifecycle()
    var kind by rememberSaveable { mutableStateOf<SportsKind?>(null) }
    LaunchedEffect(Unit) { while (true) { app.sports.refresh(); delay(5 * 60_000) } }
    LaunchedEffect(live, state.matches.size) { app.sports.findChannels() }
    fun channel(match: SportsMatch) = state.channels[match.id]?.firstOrNull()?.first?.name ?: match.broadcasters.joinToString { it.name }.ifEmpty { null }
    fun List<SportsMatch>.chosen() = filter { kind == null || it.kind == kind }
    SportsPageFrame("Spor radarı", navigator, {
        if (state.isLoading) CircularProgressIndicator(Modifier.padding(12.dp).size(22.dp), strokeWidth = 2.dp) else BarButton(Icons.Rounded.Refresh, "Yenile") { app.sports.refresh(isForced = true) }
        BarButton(Icons.Rounded.Settings, "Takımlar ve ligler") { navigator.open(Page.SportsSettings) }
    }) {
        item("dal") {
            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                item { FilterChip(kind == null, { kind = null }, { Text("Hepsi") }, Modifier.tvFocus(ChipShape, first = true)) }
                items(SportsKind.entries) { FilterChip(kind == it, { kind = it }, { Text(it.title) }, Modifier.tvFocus(ChipShape)) }
            }
        }
        if (state.teams.isEmpty()) item("takim") { CountRow("Takımını seç", null) { navigator.open(Page.SportsSettings) } }
        fun part(title: String, list: List<SportsMatch>) {
            if (list.isEmpty()) return
            item("baslik$title") { ListTitle(title) }
            items(list, { "$title${it.id}" }) { match -> MatchRow(match, channel(match)) { navigator.open(Page.Match(match)) } }
        }
        val others = state.others.chosen()
        part("Takımlarım", state.own.chosen())
        part("Kaçırma", others.filter { it.start < com.olcayaksoy01.olcstream.core.now() + 86_400 })
        part("Yaklaşanlar", others.filter { it.start >= com.olcayaksoy01.olcstream.core.now() + 86_400 }.take(40))
        part("Sonuçlar", state.results.chosen())
        if (state.matches.isEmpty()) item("bos") { Small(state.problem ?: if (state.isLoading) "Maçlar alınıyor" else "Seçtiğin liglerde yakında maç yok.") }
        item("kaynak") { Small("Maçlar TheSportsDB'den gelir. Yayıncı bilgisi 2026-2027 sezonuna göredir.") }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SportsSettingsScreen(app: OlcStreamApp, navigator: Navigator) {
    val state by app.sports.state.collectAsStateWithLifecycle()
    var text by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<SportsTeam>>(emptyList()) }
    var note by remember { mutableStateOf<String?>(null) }
    var league by remember { mutableStateOf<String?>(null) }
    var key by remember { mutableStateOf(state.key) }
    LaunchedEffect(text) {
        note = null
        results = emptyList()
        if (text.trim().length < 3) return@LaunchedEffect
        delay(700)
        try { results = app.sports.search(text.trim()); if (results.isEmpty()) note = "Takım bulunamadı. Aşağıdan ligini seçerek de bulabilirsin." } catch (error: SourceException) { note = error.message }
    }
    LaunchedEffect(league) { league?.let { app.sports.load(it) } }
    LaunchedEffect(key) { delay(1_000); if (key.trim() != app.sports.state.value.key) app.sports.setKey(key) }
    SportsPageFrame("Takımlar ve ligler", navigator) {
        item("ara") { OutlinedTextField(text, { text = it }, Modifier.fillMaxWidth().leavesWithArrows(), label = { Text("Takım ara") }, singleLine = true, shape = CardShape) }
        note?.let { item("not") { Small(it) } }
        fun teams(list: List<SportsTeam>, prefix: String) = items(list, { prefix + it.id }) { team ->
            FramedCard(onClick = { app.sports.toggle(team) }) {
                Badge(team.badge)
                Column(Modifier.weight(1f)) { Text(team.name); Small(team.leagues.mapNotNull { SportsLeague.known(it)?.name }.joinToString()) }
                Icon(if (state.isFavorite(team.id)) Icons.Rounded.Star else Icons.Rounded.StarBorder, if (state.isFavorite(team.id)) "Takımlarımdan çıkar" else "Takımlarıma ekle", tint = MaterialTheme.colorScheme.primary)
            }
        }
        teams(results, "sonuc")
        if (text.isEmpty()) {
            if (state.teams.isNotEmpty()) { item("benim") { ListTitle("Takımlarım") }; teams(state.teams, "benim") }
            item("lig") {
                Column {
                    ListTitle("Ligden takım seç")
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { items(SportsLeague.all.filter { it.hasTeams }) { FilterChip(league == it.id, { league = if (league == it.id) null else it.id }, { Text(it.name) }, Modifier.tvFocus(ChipShape)) } }
                }
            }
            league?.let { id -> val list = app.sports.teams(id).filter { !state.isFavorite(it.id) }; if (list.isEmpty()) item("bekle") { Small("Takımlar alınıyor") } else teams(list, "lig") }
            item("ligler") {
                Column {
                    ListTitle("Gösterilen ligler")
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { for ((name, list) in SportsLeague.presets) FilterChip(state.leagues.toSet() == list.toSet(), { app.sports.setLeagues(list) }, { Text(name) }, Modifier.tvFocus(ChipShape)) }
                }
            }
            for ((group, leagues) in SportsLeague.all.groupBy { it.group }) {
                item("grup$group") { ListTitle(group) }
                items(leagues, { "l${it.id}" }) { SwitchRow(it.name, it.id in state.leagues) { on -> app.sports.setLeagues(if (on) state.leagues + it.id else state.leagues - it.id) } }
            }
            item("anahtar") {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    ListTitle("Maç merkezi")
                    OutlinedTextField(key, { key = it }, Modifier.fillMaxWidth().leavesWithArrows(), label = { Text("Highlightly anahtarı") }, singleLine = true, shape = CardShape)
                    Small("Canlı skor, istatistik, tablo ve kadrolar Highlightly'den gelir. Ücretsiz anahtarını highlightly.net adresinden alıp bir kez eklemen yeterli.")
                }
            }
        }
    }
}

private enum class MatchPart(val title: String) { Channels("Kanallar"), Statistics("İstatistik"), Events("Olaylar"), Table("Tablo"), Lineups("Kadro") }

@Composable
fun MatchScreen(app: OlcStreamApp, navigator: Navigator, match: SportsMatch) {
    val state by app.sports.state.collectAsStateWithLifecycle()
    val key = state.key
    val gate = rememberAlertGate(app)
    val reminded by app.notifier.matches.collectAsStateWithLifecycle()
    var part by rememberSaveable { mutableStateOf(MatchPart.Channels) }
    var center by remember { mutableStateOf<MatchCenter?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(match.id) { app.sports.findChannels(match) }
    LaunchedEffect(key) {
        if (key.isEmpty()) return@LaunchedEffect
        val client = MatchCenter.Client(key)
        try {
            val id = client.find(match)
            if (id == null) { problem = "Bu maçın canlı bilgisi yok."; return@LaunchedEffect }
            // Günlük hak sınırlı olduğu için yalnızca maç sürerken iki dakikada bir yenilenir.
            while (true) { center = client.center(id); if (center?.isOver == true || match.state() != State.Playing) break; delay(120_000) }
        } catch (error: SourceException) { problem = error.message }
    }
    val table by produceState(emptyList<Pair<String, List<MatchCenter.Row>>>(), part, center?.id) { center?.takeIf { part == MatchPart.Table }?.let { value = quietly { MatchCenter.Client(key).standings(it.league, it.season) }.orEmpty() } }
    val lineups by produceState<List<MatchCenter.Lineup>?>(null, part, center?.id) { center?.takeIf { part == MatchPart.Lineups }?.let { value = quietly { MatchCenter.Client(key).lineups(it.id) }.orEmpty() } }
    SportsPageFrame(match.league, navigator) {
        item("skor") {
            Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (match.hasSides) Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) { Badge(match.home.badge, 64); Text(match.home.name, textAlign = TextAlign.Center) }
                    Text(center?.score ?: match.score?.takeIf { match.state() != State.Waiting } ?: if (match.hasSides) match.clockText() else match.title, fontSize = 28.sp, fontWeight = FontWeight.Bold)
                    if (match.hasSides) Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) { Badge(match.away.badge, 64); Text(match.away.name, textAlign = TextAlign.Center) }
                }
                Small(listOfNotNull("${match.dayTitle()} ${match.clockText()}", center?.let { stateName(it.state) + (it.minute?.takeIf { _ -> !center!!.isOver }?.let { minute -> " $minute'" } ?: "") }, center?.penalties?.let { "Penaltılar $it" }).joinToString(" · "))
            }
        }
        if (match.start > now()) item("hatirlat") {
            OutlinedButton({ gate { app.notifier.toggle(match) } }, Modifier.fillMaxWidth().tvFocus(CircleShape)) { Text(if (reminded.any { it.id == match.id }) "Hatırlatılacak" else "Hatırlat") }
        }
        item("bolum") { LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { items(MatchPart.entries) { FilterChip(part == it, { part = it }, { Text(it.title) }, Modifier.tvFocus(ChipShape, first = it == MatchPart.Channels)) } } }
        if (part == MatchPart.Channels) {
            val certain = state.channels[match.id].orEmpty()
            if (certain.isNotEmpty()) item("kesin") { ListTitle("Yayın akışında bu maç var") }
            items(certain, { "k${it.first.id}" }) { (channel, programme) ->
                FramedCard(onClick = { app.playback.playChannel(channel); navigator.isFull = true }) { ChannelLogo(channel.artwork, channel.name); Column { Text(channel.name); Small(programme.title) } }
            }
            val likely = state.likely[match.leagueId].orEmpty().filter { channel -> certain.none { it.first.id == channel.id } }.take(30)
            if (match.broadcasters.isNotEmpty()) item("olasi") { ListTitle("Yayıncı: ${match.broadcasters.joinToString { it.name }}") }
            items(likely, { "o${it.id}" }) { channel -> FramedCard(onClick = { app.playback.playChannel(channel); navigator.isFull = true }) { ChannelLogo(channel.artwork, channel.name); Text(channel.name) } }
            if (certain.isEmpty() && likely.isEmpty()) item("yok") { Small("Hesaplarında bu maçı gösteren kanal bulunamadı. Yayın akışı maça az kala dolar.") }
        } else if (key.isEmpty()) item("anahtar") { CountRow("Ücretsiz anahtar ekle", null) { navigator.open(Page.SportsSettings) } }
        else if (center == null) item("bekle") { Small(problem ?: "Maç bilgisi alınıyor") }
        else when (part) {
            MatchPart.Statistics -> {
                if (center!!.statistics.isEmpty()) item("yok") { Small("İstatistikler maç başlayınca gelir.") }
                items(center!!.statistics) { StatisticRow(it) }
            }
            MatchPart.Events -> {
                if (center!!.events.isEmpty()) item("yok") { Small("Henüz olay yok.") }
                items(center!!.events) { event ->
                    FramedCard {
                        Text("${event.minute}'", Modifier.width(44.dp), fontWeight = FontWeight.Bold)
                        Column(Modifier.weight(1f)) {
                            Text("${eventName(event.kind)}${event.player?.let { ", $it" } ?: ""}")
                            Small((if (event.isHome) match.home.name else match.away.name) + (event.other?.let { if (event.kind == "Substitution") ", çıkan $it" else ", asist $it" } ?: ""))
                        }
                    }
                }
            }
            MatchPart.Table -> {
                if (table.isEmpty()) item("yok") { Small("Puan tablosu alınıyor veya bu kupada tablo yok.") }
                for ((name, rows) in table) {
                    item("t$name") { ListTitle(name) }
                    items(rows, { "$name${it.team}" }) { row ->
                        FramedCard {
                            Text("${row.position}", Modifier.width(26.dp))
                            Text(row.name, Modifier.weight(1f), fontWeight = if (row.team == center!!.homeId || row.team == center!!.awayId) FontWeight.Bold else FontWeight.Normal)
                            Small("${row.played} maç, averaj ${row.difference}")
                            Text("${row.points}", fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
            MatchPart.Lineups -> {
                if (lineups.isNullOrEmpty()) item("yok") { Small(if (lineups == null) "Kadrolar alınıyor" else "Kadrolar maça yaklaşık bir saat kala açıklanır.") }
                items(lineups.orEmpty()) { team ->
                    FramedCard {
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text("${team.team} ${team.formation}", fontWeight = FontWeight.Bold)
                            Text(team.starters.joinToString("\n"), fontSize = 14.sp)
                            if (team.substitutes.isNotEmpty()) Small("Yedekler: ${team.substitutes.joinToString()}")
                        }
                    }
                }
            }
            MatchPart.Channels -> {}
        }
    }
}

@Composable
private fun StatisticRow(it: MatchCenter.Statistic) = Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
    fun text(value: Double) = if (it.isShare) "%${(value * 100).whole()}" else if (value % 1 == 0.0) "${value.toInt()}" else String.format(turkish, "%.2f", value)
    Row { Text(text(it.home), fontWeight = FontWeight.Bold); Text(statisticName(it.name), Modifier.weight(1f), textAlign = TextAlign.Center, fontSize = 14.sp); Text(text(it.away), fontWeight = FontWeight.Bold) }
    val (first, second) = MaterialTheme.colorScheme.primary to MaterialTheme.colorScheme.tertiary
    Canvas(Modifier.fillMaxWidth().height(6.dp)) {
        val total = it.home + it.away
        val middle = if (total <= 0) size.width / 2 else (size.width * it.home / total).toFloat()
        drawLine(first, Offset(0f, size.height / 2), Offset(middle, size.height / 2), size.height, StrokeCap.Butt)
        drawLine(second, Offset(middle, size.height / 2), Offset(size.width, size.height / 2), size.height, StrokeCap.Butt)
    }
}

private val statisticNames = mapOf(
    "possession" to "Topla oynama", "ball possession" to "Topla oynama", "total shots" to "Şut", "shots total" to "Şut", "shots" to "Şut",
    "shots on target" to "İsabetli şut", "shots off target" to "İsabetsiz şut", "blocked shots" to "Engellenen şut", "shots accuracy" to "Şut isabeti", "shots within penalty area" to "Ceza sahası içinden şut",
    "shots outside penalty area" to "Ceza sahası dışından şut", "corners" to "Korner", "corner kicks" to "Korner", "offsides" to "Ofsayt", "fouls" to "Faul",
    "yellow cards" to "Sarı kart", "red cards" to "Kırmızı kart", "goalkeeper saves" to "Kurtarış", "saves" to "Kurtarış", "total passes" to "Pas",
    "passes total" to "Pas", "successful passes" to "İsabetli pas", "passes accuracy" to "Pas isabeti", "pass accuracy" to "Pas isabeti", "expected goals" to "Gol beklentisi",
    "big chances" to "Net pozisyon", "free kicks" to "Serbest vuruş", "throw-ins" to "Taç", "goal kicks" to "Aut", "crosses" to "Orta",
    "tackles" to "Top kapma", "interceptions" to "Pas arası",
)
private fun statisticName(name: String) = statisticNames[name.lowercase(Locale.ROOT)] ?: name

private val eventNames = mapOf(
    "Goal" to "Gol", "Own Goal" to "Kendi kalesine", "Penalty" to "Penaltı golü", "Missed Penalty" to "Kaçan penaltı", "Yellow Card" to "Sarı kart",
    "Red Card" to "Kırmızı kart", "Substitution" to "Oyuncu değişikliği", "VAR Goal Confirmed" to "VAR: Gol geçerli", "VAR Goal Cancelled" to "VAR: Gol iptal", "VAR Goal Cancelled - Offside" to "VAR: Ofsayt, gol iptal",
    "VAR Penalty" to "VAR: Penaltı", "VAR Penalty Cancelled" to "VAR: Penaltı iptal",
)
private fun eventName(name: String) = eventNames[name] ?: name

private fun stateName(state: String) = when (state) {
    "Not started" -> "Başlamadı"
    "First half" -> "İlk yarı"
    "Half time" -> "Devre arası"
    "Second half" -> "İkinci yarı"
    "Extra time" -> "Uzatmalar"
    "Break time" -> "Ara"
    "Penalties" -> "Penaltılar"
    "Finished", "Finished after penalties", "Finished after extra time" -> "Bitti"
    "Postponed" -> "Ertelendi"
    "Cancelled" -> "İptal edildi"
    "Abandoned" -> "Yarıda kaldı"
    "Awarded" -> "Hükmen"
    "Suspended", "Interrupted" -> "Durdu"
    else -> state
}
