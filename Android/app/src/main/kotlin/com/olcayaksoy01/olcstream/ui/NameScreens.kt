package com.olcayaksoy01.olcstream.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.Genre
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.ProviderTitle
import com.olcayaksoy01.olcstream.core.SmartList
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.TitleInfo
import com.olcayaksoy01.olcstream.data.Names
import com.olcayaksoy01.olcstream.data.shownName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/** Yeni ad sorar. Boş ad, asıl adı geri getirir. */
@Composable
fun RenameDialog(name: String, close: () -> Unit, save: (String) -> Unit) {
    var text by remember { mutableStateOf(name) }
    AlertDialog(
        close, title = { Text("Yeniden adlandır") },
        text = { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { Field(text, { text = it }, "Ad") { save(text); close() }; Hint("Yalnızca görünen ad değişir."); TextButton({ save(""); close() }) { Text("Asıl adına dön") } } },
        confirmButton = { TextButton({ save(text); close() }) { Text("Kaydet") } }, dismissButton = { TextButton(close) { Text("Vazgeç") } })
}

@Composable
fun HiddenWordsScreen(navigator: Navigator) {
    var word by remember { mutableStateOf("") }
    fun add() { if (word.isNotBlank()) { Names.hide(Names.words + word); word = "" } }
    SettingsPage("Silinecek kelimeler", navigator) {
        Field(word, { word = it }, "Kelime, örneğin Dublaj") { add() }
        WorkButton("Ekle", false, word.isNotBlank()) { add() }
        Hint("Bu kelimeler film ve dizi adlarında görünmez. Kanal adları değişmez.")
        for (one in Names.words) FramedCard(onClick = { Names.hide(Names.words - one) }) {
            Text(one, Modifier.weight(1f), fontSize = 16.sp)
            Icon(Icons.Rounded.Close, "Kaldır", tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** Afişi veya bilgisi yanlış gelen film ve dizinin doğrusu buradan seçilir. */
@Composable
fun MatchFixScreen(app: OlcStreamApp, navigator: Navigator, item: MediaItem) {
    val titles by app.extras.titles.collectAsStateWithLifecycle()
    var query by remember { mutableStateOf(ProviderTitle.of(item.shownName).name) }
    var results by remember { mutableStateOf<List<TitleInfo>?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(query) {
        if (query.trim().length < 2) { results = emptyList(); return@LaunchedEffect }
        delay(400)
        try { results = titles.guide.search(query.trim(), item.kind); problem = null } catch (_: SourceException) { results = emptyList(); problem = "Aranamadı. İnternetini kontrol edip yeniden dene." }
    }
    fun choose(title: TitleInfo?) { Names.match(app.library.catalog(item.kind).value.variants(item), title); navigator.back() }
    SettingsPage("Eşleşmeyi düzelt", navigator) {
        Field(query, { query = it }, "Film veya dizi adı") {}
        val chosen = Names.match(item)
        if (chosen != null) CountRow("Seçimimi kaldır", null) { choose(null) }
        problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        when (val found = results) {
            null -> Busy()
            else -> {
                if (found.isEmpty() && problem == null) Hint("Bulunamadı. Yabancı adını yazmayı dene.")
                for (title in found.take(20)) FramedCard(onClick = { choose(title) }, first = title === found.first()) {
                    Artwork(title.poster, title.name, Modifier.width(54.dp).aspectRatio(2 / 3f), shape = CardShape)
                    Column(Modifier.weight(1f)) { Text(title.name, fontSize = 16.sp, fontWeight = FontWeight.Medium); title.year?.let { Hint("$it") } }
                    if (chosen?.id == title.id) Icon(Icons.Rounded.Check, "Seçili", tint = MaterialTheme.colorScheme.primary)
                }
            }
        }
    }
}

@Composable
fun SmartListScreen(app: OlcStreamApp, navigator: Navigator, id: String) {
    val list = Names.lists.firstOrNull { it.id == id }
    LaunchedEffect(list == null) { if (list == null) navigator.back() }
    if (list == null) return
    val catalog by app.library.catalog(list.kind).collectAsStateWithLifecycle()
    val items by produceState<List<MediaItem>?>(null, list, catalog) { value = withContext(Dispatchers.Default) { list.items(catalog) } }
    Column(Modifier.fillMaxSize()) {
        TopBar(list.name, navigator::back) { BarButton(Icons.Rounded.Tune, "Düzenle") { navigator.open(Page.SmartEdit(list)) } }
        items.let { found ->
            when {
                found == null -> Box(Modifier.fillMaxWidth().padding(32.dp), Alignment.Center) { CircularProgressIndicator() }
                found.isEmpty() -> Box(Modifier.padding(16.dp)) { Hint("Kurala uyan yok. Kuralı gevşetmeyi dene. Puanı veya eklenme gününü her hesap bildirmez.") }
                else -> PosterGrid(found, navigator::open)
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SmartEditScreen(navigator: Navigator, old: SmartList) {
    val isNew = remember { Names.lists.none { it.id == old.id } }
    var list by remember { mutableStateOf(old) }
    var first by remember { mutableStateOf(old.firstYear?.toString().orEmpty()) }
    var last by remember { mutableStateOf(old.lastYear?.toString().orEmpty()) }
    fun save() {
        if (list.name.isBlank()) return
        Names.save(list.copy(name = list.name.trim(), firstYear = first.toIntOrNull(), lastYear = last.toIntOrNull()))
        navigator.back()
    }
    SettingsPage(if (isNew) "Yeni akıllı liste" else "Akıllı liste", navigator) {
        Field(list.name, { list = list.copy(name = it) }, "Liste adı") { save() }
        WorkButton("Kaydet", false, list.name.isNotBlank()) { save() }
        ListTitle("Kurallar")
        Choices("En az puan", listOf(0.0, 5.0, 6.0, 7.0, 7.5, 8.0, 8.5, 9.0), list.rating, { if (it == 0.0) "Fark etmez" else "$it".removeSuffix(".0").replace('.', ',') }) { list = list.copy(rating = it) }
        Field(first, { first = it.filter(Char::isDigit).take(4) }, "İlk yıl (boşsa fark etmez)", KeyboardType.Number)
        Field(last, { last = it.filter(Char::isDigit).take(4) }, "Son yıl (boşsa fark etmez)", KeyboardType.Number)
        Choices("Eklenme", listOf(0, 1, 3, 7, 30, 90), list.days, { if (it == 0) "Fark etmez" else "Son $it gün" }) { list = list.copy(days = it) }
        SwitchRow("Yalnızca 4K", list.onlyUltraHD) { list = list.copy(onlyUltraHD = it) }
        Field(list.word, { list = list.copy(word = it) }, "Adında geçen kelime")
        Hint("Puan, hesabının bildirdiği puandır ve listeler bir kez yenilenince görünür. Bir bilgi istersen onu bildirmeyen yapımlar listeye girmez.")
        ListTitle("Türler")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            for (genre in Genre.entries) FilterChip(genre in list.genres, { list = list.copy(genres = if (genre in list.genres) list.genres - genre else list.genres + genre) }, { Text(genre.title) }, Modifier.tvFocus(ChipShape))
        }
        Choices("Sıralama", SmartList.Order.entries, list.order, { it.title }) { list = list.copy(order = it) }
        if (!isNew) CountRow("Listeyi sil", null) { Names.delete(old); navigator.back() }
    }
}
