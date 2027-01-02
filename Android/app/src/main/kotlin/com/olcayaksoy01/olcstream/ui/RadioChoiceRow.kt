package com.olcayaksoy01.olcstream.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.CardSection
import com.olcayaksoy01.olcstream.core.RadioChoice
import com.olcayaksoy01.olcstream.core.RadioCountry
import com.olcayaksoy01.olcstream.core.RadioDirectory
import com.olcayaksoy01.olcstream.core.RadioGenre
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.TurkishMix
import com.olcayaksoy01.olcstream.core.searchKey
import com.olcayaksoy01.olcstream.core.tr

/** Kartların altındaki satır: seçili liste ve sıra görünür, dokununca seçim penceresi açılır. `onPick`: seçilen liste. */
@Composable
internal fun RadioChoiceRow(app: OlcStreamApp, part: RadioPart, chosen: String, categories: List<String>, problem: String?, retry: () -> Unit, onPick: (String) -> Unit) {
    val options by app.library.options.collectAsStateWithLifecycle()
    val isShuffled = options.isShuffled(CardSection.Radio, LocalIsTv.current)
    var isOpen by remember { mutableStateOf(false) }
    val list = if (chosen.isEmpty()) part.everything else RadioChoice.title(chosen)
    FramedCard(onClick = { if (problem != null) retry(); isOpen = true }) {
        Text(tr("Ne çalsın"), fontSize = 16.sp, maxLines = 1)
        Text(
            problem ?: (list + " · " + if (isShuffled) tr("Karışık") else tr("Sırayla")), Modifier.weight(1f).padding(start = 12.dp),
            color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp, textAlign = TextAlign.End, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    if (isOpen) RadioChoiceDialog(part, chosen, isShuffled, categories, { isOpen = false }, { on -> app.library.updateOptions { it.copy(radioShuffled = on) } }) { id ->
        val key = part.list ?: return@RadioChoiceDialog
        app.library.updateOptions { it.copy(radioLists = if (id.isEmpty()) it.radioLists - key else it.radioLists + (key to id)) }
        onPick(id)
    }
}

@Composable
private fun RadioChoiceDialog(part: RadioPart, chosen: String, isShuffled: Boolean, categories: List<String>, onClose: () -> Unit, onOrder: (Boolean) -> Unit, onPick: (String) -> Unit) {
    var query by remember { mutableStateOf("") }
    var hasFailed by remember { mutableStateOf(false) }
    val countries by produceState<List<RadioCountry>?>(null, part) {
        if (part == RadioPart.Countries) value = try { RadioDirectory().countries() } catch (_: SourceException) { hasFailed = true; emptyList() }
    }
    // Kimlik, ad ve radyo sayısı.
    val all = remember(part, countries, categories) {
        when (part) {
            RadioPart.Countries -> countries.orEmpty().map { Triple(RadioChoice.id(it), it.name, it.stations as Int?) }
            RadioPart.Genres -> TurkishMix.entries.map { Triple(RadioChoice.id(it), it.title, null) } + RadioGenre.entries.map { Triple(RadioChoice.id(it), it.title, null) }
            RadioPart.Account -> categories.map { Triple(it, it, null) }
            RadioPart.Favorites -> emptyList()
        }
    }
    val words = query.trim().searchKey
    val found = remember(all, words) { if (words.isEmpty()) listOf(Triple("", part.everything, null)) + all else all.filter { words in it.second.searchKey } }
    val place = rememberLazyListState()
    // Üstte sıra, arama ve başlıklar durur. Seçili liste açılışta görünür.
    LaunchedEffect(all.isEmpty()) { found.indexOfFirst { it.first == chosen }.let { if (it > 3) place.scrollToItem(it + 3) } }
    AlertDialog(onClose, title = { Text(tr("Ne çalsın")) }, text = {
        CompositionLocalProvider(LocalPageFocus provides remember { PageFocus() }, LocalMenuFocus provides remember { MenuFocus() }) {
            LazyColumn(Modifier.heightIn(max = 460.dp), place, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                item("sira") { ListTitle(tr("Çalma sırası")) }
                items(listOf(false, true), key = { "sira-$it" }) { on -> Option(if (on) tr("Karışık") else tr("Sırayla"), on == isShuffled, first = on == isShuffled) { onOrder(on) } }
                if (part.list == null) return@LazyColumn
                item("baslik") { ListTitle(tr("Hangi radyolar")) }
                if (all.size > 12) item("ara") { RadioSearch(tr("Ara"), query) { query = it } }
                items(found, key = { "liste-${it.first}" }) { (id, title, count) -> Option(title + count?.let { "  ($it)" }.orEmpty(), id == chosen) { onPick(id); onClose() } }
                if (part == RadioPart.Countries && countries == null) item("bekle") { Box(Modifier.fillMaxWidth().padding(16.dp), Alignment.Center) { CircularProgressIndicator() } }
                else if (hasFailed) item("olmadi") { Text(tr("Radyo listesi alınamadı"), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            }
        }
    }, confirmButton = { TextButton(onClose) { Text(tr("Kapat")) } })
}
