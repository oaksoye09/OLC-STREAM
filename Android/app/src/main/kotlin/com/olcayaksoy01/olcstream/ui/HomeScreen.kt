package com.olcayaksoy01.olcstream.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.MediaKind

@Composable
fun HomeScreen(app: OlcStreamApp, navigator: Navigator) {
    val library = app.library
    val accounts by library.accounts.collectAsStateWithLifecycle()
    val isReady by library.isReady.collectAsStateWithLifecycle()
    val isRefreshing by library.isRefreshing.collectAsStateWithLifecycle()
    val problems by library.problems.collectAsStateWithLifecycle()
    val live by library.catalog(MediaKind.Live).collectAsStateWithLifecycle()
    val movies by library.catalog(MediaKind.Movie).collectAsStateWithLifecycle()
    val series by library.catalog(MediaKind.Series).collectAsStateWithLifecycle()
    val favorites by library.favorites.collectAsStateWithLifecycle()
    val recents by library.recentChannels.collectAsStateWithLifecycle()
    val progress by library.progress.collectAsStateWithLifecycle()
    val unfinished = remember(progress) { progress.filter { !it.isFinished || it.episode != null }.take(20) }

    Column(Modifier.fillMaxSize()) {
        TopBar("Ana sayfa") {
            if (isRefreshing) CircularProgressIndicator(Modifier.padding(12.dp).size(22.dp), strokeWidth = 2.dp)
            else if (accounts.isNotEmpty()) BarButton(Icons.Rounded.Refresh, "Listeleri yenile") { library.refresh() }
            BarButton(Icons.Rounded.Search, "Ara") { navigator.open(Page.Search) }
            BarButton(Icons.Rounded.Settings, "Ayarlar") { navigator.open(Page.Settings) }
        }
        if (!isReady || (live.isEmpty && movies.isEmpty && series.isEmpty)) {
            Box(Modifier.weight(1f)) { EmptyLibrary(app, navigator, "içerik") }
            return@Column
        }
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            item("hava") { WeatherStrip(app, navigator) }
            for ((id, message) in problems) item("sorun$id") {
                FramedCard(Modifier.padding(horizontal = 16.dp), onClick = { navigator.open(Page.AccountInfo(id)) }) {
                    Column {
                        Text("${library.account(id)?.name ?: "Hesap"} yenilenemedi", fontSize = 15.sp)
                        Text(message, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            if (unfinished.isNotEmpty()) item("devam") {
                Column {
                    ShelfTitle("İzlemeye devam et")
                    LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        itemsIndexed(unfinished, key = { _, entry -> entry.item.id }) { index, entry ->
                            Poster(
                                entry.item, Modifier.width(128.dp), entry.fraction, entry.episode?.let { "${entry.season}. sezon $it. bölüm" } ?: "${clock(entry.duration - entry.position)} kaldı",
                                onLongClick = { library.forget(entry) }, first = index == 0) { navigator.open(entry.item) }
                        }
                    }
                }
            }
            if (recents.isNotEmpty()) item("son") { ChannelShelf("Son izlenen kanallar", recents.take(15), unfinished.isEmpty(), onOpen = navigator::open) }
            val channels = favorites.filter { it.kind == MediaKind.Live }
            if (channels.isNotEmpty()) item("favoriKanal") { ChannelShelf("Favori kanallar", channels, false, onOpen = navigator::open) }
            val titles = favorites.filter { it.kind != MediaKind.Live }
            if (titles.isNotEmpty()) item("favoriler") {
                PosterShelf("Favoriler", titles, { navigator.open(Page.Shelf(MediaKind.Movie, ShelfKind.Favorites, "", "Favoriler")) }, onOpen = navigator::open)
            }
            item("yeniFilm") { PosterShelf("Yeni eklenen filmler", movies.newest, { navigator.open(Page.Shelf(MediaKind.Movie, ShelfKind.Newest, "", "Yeni eklenen filmler")) }, unfinished.isEmpty() && recents.isEmpty(), navigator::open) }
            item("yeniDizi") { PosterShelf("Yeni eklenen diziler", series.newest, { navigator.open(Page.Shelf(MediaKind.Series, ShelfKind.Newest, "", "Yeni eklenen diziler")) }, onOpen = navigator::open) }
            for (genre in movies.genres.take(8)) item("tur${genre.id}") {
                PosterShelf(genre.title, genre.items, { navigator.open(Page.Shelf(MediaKind.Movie, ShelfKind.Genre, genre.id, genre.title)) }, onOpen = navigator::open)
            }
        }
    }
}

@Composable
fun ChannelShelf(title: String, channels: List<MediaItem>, first: Boolean, onMore: (() -> Unit)? = null, onOpen: (MediaItem) -> Unit) {
    Column {
        ShelfTitle(title, onMore)
        LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            itemsIndexed(channels, key = { _, channel -> channel.id }) { index, channel ->
                Column(Modifier.width(104.dp).tap(first = first && index == 0) { onOpen(channel) }, horizontalAlignment = Alignment.CenterHorizontally) {
                    Artwork(channel.artwork, channel.name, Modifier.width(104.dp).height(70.dp).clip(CardShape), ContentScale.Fit)
                    Text(channel.name, Modifier.padding(4.dp), fontSize = 12.sp, lineHeight = 15.sp, maxLines = 2, minLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
                }
            }
        }
    }
}
