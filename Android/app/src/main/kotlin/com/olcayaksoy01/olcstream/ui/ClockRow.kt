package com.olcayaksoy01.olcstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.app
import com.olcayaksoy01.olcstream.core.PageSpot
import com.olcayaksoy01.olcstream.core.PlayerSpot
import com.olcayaksoy01.olcstream.data.Look
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.delay

/** Sekmelerin üst düğmelerinin altına konacak satır. Yeri orası değilse boştur. */
val LocalUnderBar = staticCompositionLocalOf<(@Composable () -> Unit)?> { null }

private val date = DateTimeFormatter.ofPattern("d MMM EEE", Locale.forLanguageTag("tr"))
private fun dateAndHour(look: Look, now: Long) = listOfNotNull(Instant.ofEpochSecond(now).atZone(ZoneId.systemDefault()).format(date).takeIf { look.date }, hour(now).takeIf { look.clock }).joinToString("  ")

/** Şehir, hava, tarih ve saat. Basınca hava sayfası açılır. */
@Composable
fun ClockRow(app: OlcStreamApp, navigator: Navigator, modifier: Modifier = Modifier) {
    val look = LocalLook.current
    val state by app.weather.state.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { while (true) { app.weather.refresh(); delay(5 * 60_000) } }
    val weather = state.weather?.takeIf { state.isOn }
    val time = dateAndHour(look, rememberSeconds())
    if (weather == null && time.isEmpty()) return
    Row(
        modifier.padding(horizontal = 16.dp, vertical = 4.dp).fillMaxWidth().tap(CircleShape) { navigator.open(Page.Weather) }.background(MaterialTheme.colorScheme.surfaceContainerHigh, CircleShape).padding(horizontal = 16.dp, vertical = 9.dp),
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        if (weather != null) {
            Text("${weather.symbol}  ${listOfNotNull(state.city, state.temperatureText, weather.summary).joinToString(" · ")}", Modifier.weight(1f, fill = false), fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            state.rainChance?.let { Text("☂ %$it", fontSize = 14.sp, maxLines = 1, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            if (state.showsWarnings && !state.details?.warnings.isNullOrEmpty()) Text("⚠️", fontSize = 14.sp)
        }
        Text(time, Modifier.weight(1f), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, textAlign = androidx.compose.ui.text.style.TextAlign.End)
    }
}

/** Görüntünün üstünde, seçilen köşede duran saat ve hava. Düğmeler görünürken onların yanında durur. */
@Composable
fun BoxScope.PlacedClock(usual: Alignment = Alignment.TopEnd) {
    val place = when (LocalLook.current.playerSpot) {
        PlayerSpot.Automatic -> usual
        PlayerSpot.TopStart -> Alignment.TopStart
        PlayerSpot.Top -> Alignment.TopCenter
        PlayerSpot.TopEnd -> Alignment.TopEnd
        PlayerSpot.BottomStart -> Alignment.BottomStart
        PlayerSpot.Bottom -> Alignment.BottomCenter
        PlayerSpot.BottomEnd -> Alignment.BottomEnd
        PlayerSpot.Hidden -> return
    }
    ClockBadge(Modifier.align(place).padding(horizontal = if (LocalIsTv.current) 32.dp else 14.dp, vertical = if (LocalIsTv.current) 20.dp else 10.dp))
}

@Composable
fun ClockBadge(modifier: Modifier = Modifier) {
    val app = LocalContext.current.app
    val look = LocalLook.current
    val state by app.weather.state.collectAsStateWithLifecycle()
    if (look.playerSpot == PlayerSpot.Hidden) return
    val degree = state.temperatureText?.takeIf { look.playerWeather && state.isOn }?.let { listOfNotNull(state.weather?.symbol, it).joinToString(" ") }
    val text = listOfNotNull(degree, dateAndHour(look, rememberSeconds()).ifEmpty { null }).joinToString("  ")
    if (text.isEmpty()) return
    Text(text, modifier, Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, style = androidx.compose.ui.text.TextStyle(shadow = androidx.compose.ui.graphics.Shadow(Color.Black.copy(alpha = 0.8f), blurRadius = 6f)))
}

/** Saat, tarih ve havanın görünmesi ve yeri. */
@Composable
fun ClockChoices(app: OlcStreamApp) {
    val look by app.library.look.collectAsStateWithLifecycle()
    SwitchRow("Saati göster", look.clock) { on -> app.library.updateLook { it.copy(clock = on) } }
    SwitchRow("Tarihi göster", look.date) { on -> app.library.updateLook { it.copy(date = on) } }
    val weather by app.weather.state.collectAsStateWithLifecycle()
    SwitchRow("Hava durumunu göster", weather.isOn) { on -> app.weather.update { it.copy(isOn = on) } }
    SwitchRow("İzlerken havayı göster", look.playerWeather) { on -> app.library.updateLook { it.copy(playerWeather = on) } }
    Choices("Sayfalardaki yeri", PageSpot.entries, look.pageSpot, { it.title }) { spot -> app.library.updateLook { it.copy(pageSpot = spot) } }
    Choices("İzlerken yeri", PlayerSpot.entries, look.playerSpot, { it.title }) { spot -> app.library.updateLook { it.copy(playerSpot = spot) } }
    Hint("İzlerken düğmeler görününce yazı onlara yer açar.")
}
