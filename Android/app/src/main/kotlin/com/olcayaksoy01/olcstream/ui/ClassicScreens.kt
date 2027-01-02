package com.olcayaksoy01.olcstream.ui
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AddCircle
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.AutoFixHigh
import androidx.compose.material.icons.rounded.Bookmarks
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.CalendarViewDay
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.Group
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.Theaters
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.Catalog
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.SmartList
import com.olcayaksoy01.olcstream.data.Names
import com.olcayaksoy01.olcstream.data.shownTitle
import java.util.UUID
import kotlinx.coroutines.launch

private val FolderTint = Color(0xFFE8943A)
private val StarTint = Color(0xFFF2C230)

/** Klasik arayüzün kutusu. `count` sağda, `note` adın altında yazar. */
private class Folder(val id: String, val title: String, val icon: ImageVector = Icons.Rounded.Folder, val tint: Color = FolderTint, val count: Int? = null, val note: String? = null, val open: () -> Unit)

private fun LazyGridScope.title(text: String) = item("baslik-$text", span = { GridItemSpan(maxLineSpan) }) { ListTitle(text) }

private fun LazyGridScope.folders(list: List<Folder>, first: String?) = items(list, key = { it.id }) { folder ->
    Row(
        Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainer, CardShape).tap(CardShape, first = folder.id == first, onClick = folder.open).heightIn(min = 62.dp).padding(horizontal = 12.dp, vertical = 8.dp),
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Icon(folder.icon, null, Modifier.size(22.dp), folder.tint)
        Column(Modifier.weight(1f)) {
            Text(folder.title, fontSize = 14.sp, lineHeight = 17.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            folder.note?.let { Text(it, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
        folder.count?.let { Text("$it", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant) }
    }
}

/** İki sütun klasör, televizyonda ekrana sığdığı kadar. */
@Composable
private fun FolderGrid(top: List<Folder>, groups: List<Pair<String, List<Folder>>>) {
    val grid = rememberLazyGridState()
    val shown = growing(groups.sumOf { it.second.size }, 4, grid.firstVisibleItemIndex > 0, enough = 24, step = 4)
    LazyVerticalGrid(
        GridCells.Adaptive(if (LocalIsTv.current) 220.dp else 150.dp), state = grid, contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        val first = (top + groups.flatMap { it.second }).firstOrNull()?.id
        folders(top, first)
        var left = shown
        for ((name, list) in groups) if (list.isNotEmpty() && left > 0) { title(name); folders(list.take(left), first); left -= list.size }
    }
}

/** Canlı'nın ilk sayfası. Yayın ancak klasöre girince açılır. */
@Composable
fun LiveFolders(app: OlcStreamApp, navigator: Navigator) {
    val catalog by app.library.catalog(MediaKind.Live).collectAsStateWithLifecycle()
    val favorites by app.library.favorites.collectAsStateWithLifecycle()
    val recents by app.library.recentChannels.collectAsStateWithLifecycle()
    Column(Modifier.fillMaxSize()) {
        TopBar("Canlı") {
            BarButton(Icons.Rounded.CalendarViewDay, "TV rehberi") { navigator.open(Page.Guide) }
            BarButton(Icons.Rounded.Search, "Ara") { navigator.open(Page.Search) }
        }
        if (catalog.isEmpty) { EmptyLibrary(app, navigator, "kanal"); return@Column }
        val own = favorites.count { it.kind == MediaKind.Live }
        // Boş klasöre girilmez, yoksa ilk kategori açılırdı.
        val top = listOfNotNull(
            if (own == 0) null else Folder("favori", "Favori kanallar", Icons.Rounded.Star, StarTint, note = "$own kanal") { navigator.openFolder(LIVE_FAVORITES) },
            if (recents.isEmpty()) null else Folder("son", "Son izlenen kanallar", Icons.Rounded.History, StarTint, note = "${recents.size} kanal") { navigator.openFolder(LIVE_RECENTS) },
            Folder("oynayan", "Oynayan filmler", Icons.Rounded.Theaters, MaterialTheme.colorScheme.primary) { navigator.open(Page.OnAir) },
            Folder("coklu", "Çoklu ekran", Icons.Rounded.GridView, MaterialTheme.colorScheme.primary) { navigator.open(Page.Screens) })
        FolderGrid(top, listOf("Kategoriler" to catalog.liveSections.map { section -> Folder("k-${section.id}", section.shownTitle, note = "${section.items.size} kanal") { navigator.openFolder(section.id) } }))
    }
}

/** Film ve Dizi'nin ilk sayfası. */
@Composable
fun LibraryFolders(app: OlcStreamApp, navigator: Navigator, kind: MediaKind, catalog: Catalog) {
    val isMovie = kind == MediaKind.Movie
    val accent = MaterialTheme.colorScheme.primary
    val look = LocalLook.current
    fun shelf(shelf: ShelfKind, id: String, title: String) = { navigator.open(Page.Shelf(kind, shelf, id, title)) }
    Column(Modifier.fillMaxSize()) {
        TopBar(if (isMovie) "Filmler" else "Diziler") { BarButton(Icons.Rounded.Search, "Ara") { navigator.open(Page.Search) } }
        val history = if (isMovie) "Film geçmişi" else "Dizi geçmişi"
        val newest = if (isMovie) "Son eklenen filmler" else "Son eklenen diziler"
        val top = listOf(
            Folder("favori", "Favoriler", Icons.Rounded.Star, StarTint, open = shelf(ShelfKind.Favorites, "", if (isMovie) "Favori filmler" else "Favori diziler")),
            Folder("gecmis", history, Icons.Rounded.History, StarTint, open = shelf(ShelfKind.History, "", history)),
            Folder("yeni", newest, Icons.Rounded.AutoAwesome, StarTint, open = shelf(ShelfKind.Newest, "", newest)),
            Folder("akilliEkle", "Akıllı liste ekle", Icons.Rounded.AddCircle, accent) { navigator.open(Page.SmartEdit(SmartList(UUID.randomUUID().toString(), "", kind))) },
        ) + Names.lists.filter { it.kind == kind }.map { list -> Folder("a-${list.id}", list.name, Icons.Rounded.AutoFixHigh, accent) { navigator.open(Page.Smart(list.id)) } }
        val genres = if (look.showsGenres) catalog.genres.map { Folder("t-${it.id}", it.title, count = it.items.size, open = shelf(ShelfKind.Genre, it.id, it.title)) } else emptyList()
        FolderGrid(top, listOf("Türler" to genres, "Kategoriler" to catalog.sections.map { Folder("k-${it.id}", it.shownTitle, count = it.items.size, open = shelf(ShelfKind.Category, it.id, it.shownTitle)) }))
    }
}

/** Düğmenin altında açılan menü, televizyonda kumandayla gezilen pencere. */
@Composable
private fun BarMenu(icon: ImageVector, label: String, content: @Composable (close: () -> Unit) -> Unit) {
    var isOpen by remember { mutableStateOf(false) }
    val close = { isOpen = false }
    Box {
        BarButton(icon, label) { isOpen = true }
        if (!LocalIsTv.current) DropdownMenu(isOpen, close) { content(close) }
    }
    if (isOpen && LocalIsTv.current) AlertDialog(close, title = { Text(label) }, confirmButton = { TextButton(close) { Text("Kapat") } }, text = {
        // Pencere arkadaki sayfanın ve menünün kumanda yerini değiştirmez.
        CompositionLocalProvider(LocalPageFocus provides remember { PageFocus() }, LocalMenuFocus provides remember { MenuFocus() }) {
            Column(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()), Arrangement.spacedBy(6.dp)) { content(close) }
        }
    })
}

@Composable
private fun MenuRow(title: String, icon: ImageVector? = null, isOn: Boolean = false, onClick: () -> Unit) {
    if (LocalIsTv.current) Option(title, isOn, onClick = onClick)
    else DropdownMenuItem({ Text(title) }, onClick, Modifier.semantics { selected = isOn }, leadingIcon = {
        val shown = if (isOn) Icons.Rounded.Check else icon
        if (shown != null) Icon(shown, null, tint = if (isOn) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
    })
}

/** Hesapları açıp kapatır, profili değiştirir. */
@Composable
fun AccountsButton(app: OlcStreamApp, navigator: Navigator) {
    val all by app.library.accounts.collectAsStateWithLifecycle()
    val profiles by app.library.profiles.collectAsStateWithLifecycle()
    val active by app.library.profile.collectAsStateWithLifecycle()
    val accounts = all.filter { !it.isAddon }
    if (accounts.isEmpty()) return
    BarMenu(Icons.Rounded.Group, "Hesaplar") { close ->
        // Son görünen hesap gizlenemez, yoksa bütün listeler boşalır.
        for (account in accounts) MenuRow(account.name, isOn = !account.isHidden) { if (account.isHidden || accounts.count { !it.isHidden } > 1) app.library.setHidden(account, !account.isHidden) }
        if (profiles.size > 1) {
            HorizontalDivider()
            Box(Modifier.padding(horizontal = 12.dp, vertical = 6.dp)) { Hint("Profil: ${active.name}") }
            for (profile in profiles) MenuRow("${profile.emoji} ${profile.name}", isOn = profile.id == active.id) { close(); app.library.scope.launch { app.library.openProfile(profile.id) } }
        }
        HorizontalDivider()
        MenuRow("Hesapları yönet", Icons.Rounded.Tune) { close(); navigator.open(Page.Accounts) }
        MenuRow("Hesap ekle", Icons.Rounded.Add) { close(); navigator.open(Page.AddAccount()) }
    }
}

/** Klasik ana sayfanın üstü: solda menü, sağda hesaplar. */
@Composable
fun ClassicHomeBar(app: OlcStreamApp, navigator: Navigator, isRefreshing: Boolean, hasDiscover: Boolean) {
    val context = LocalContext.current
    var waits by remember { mutableStateOf(false) }
    LaunchedEffect(isRefreshing) { if (!isRefreshing && waits) { waits = false; Toast.makeText(context, "İçerik yenilendi", Toast.LENGTH_SHORT).show() } }
    Column {
        Row(Modifier.fillMaxWidth().statusBarsPadding().heightIn(min = 56.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            BarMenu(Icons.Rounded.MoreHoriz, "Menü") { close ->
                fun open(page: Page) { close(); navigator.open(page) }
                MenuRow("Ayarlar", Icons.Rounded.Settings) { open(Page.Settings) }
                MenuRow("Yenile", Icons.Rounded.Refresh) { close(); waits = true; app.library.refresh() }
                MenuRow("Ara", Icons.Rounded.Search) { open(Page.Search) }
                HorizontalDivider()
                MenuRow("Ne izlesem?", Icons.Rounded.AutoFixHigh) { open(Page.Discover(DiscoverPlace.Suggestions)) }
                MenuRow("Takvim", Icons.Rounded.CalendarMonth) { open(Page.Calendar) }
                MenuRow("Kitaplık", Icons.Rounded.Bookmarks) { open(Page.Saved) }
                if (hasDiscover) MenuRow("Keşfet", Tab.Discover.icon) { close(); navigator.open(Tab.Discover) }
            }
            Spacer(Modifier.weight(1f))
            if (isRefreshing) Busy()
            AccountsButton(app, navigator)
        }
        LocalUnderBar.current?.invoke()
    }
}
