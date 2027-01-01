package com.olcayaksoy01.olcstream.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.LiveTv
import androidx.compose.material.icons.rounded.Movie
import androidx.compose.material.icons.rounded.Radio
import androidx.compose.material.icons.rounded.VideoLibrary
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.vector.ImageVector
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.player.Playback

enum class Tab(val title: String, val icon: ImageVector) {
    Home("Ana sayfa", Icons.Rounded.Home), Live("Canlı", Icons.Rounded.LiveTv), Movie("Film", Icons.Rounded.Movie),
    Series("Dizi", Icons.Rounded.VideoLibrary), Radio("Radyo", Icons.Rounded.Radio),
}

sealed interface Page {
    data class Shelf(val kind: MediaKind, val shelf: ShelfKind, val id: String, val title: String) : Page
    data class Title(val item: MediaItem) : Page
    data class AllSeries(val kind: MediaKind) : Page
    data class Series(val kind: MediaKind, val id: String, val title: String) : Page
    data class Arrange(val section: String) : Page
    data object Guide : Page
    data object ChildSettings : Page
    data object Search : Page
    data object Settings : Page
    data class AddAccount(val editing: String? = null) : Page
    data class AccountInfo(val id: String) : Page
    data object Import : Page
}

enum class ShelfKind { Genre, Category, Newest, Favorites }

/** Açık sekme ve üstündeki sayfalar. */
class Navigator(private val playback: Playback) {
    var tab by mutableStateOf(Tab.Home)
    val pages = mutableStateListOf<Page>()
    /** Canlı yayın bütün ekranı kaplıyor. */
    var isFull by mutableStateOf(false)
    /** Canlı'da seçilen kategori. */
    var liveSection by mutableStateOf<String?>(null)
    val page get() = pages.lastOrNull()

    fun open(page: Page) { if (this.page != page) pages += page }
    fun back() { pages.removeLastOrNull() }
    private fun <T> MutableList<T>.removeLastOrNull() { if (isNotEmpty()) removeAt(lastIndex) }

    fun open(tab: Tab) {
        pages.clear()
        if (tab != Tab.Live && playback.state.value.isLive) playback.stop()
        this.tab = tab
    }

    fun open(item: MediaItem) {
        if (item.kind == MediaKind.Live) {
            pages.clear()
            tab = Tab.Live
            playback.playChannel(item)
        } else {
            open(Page.Title(item))
        }
    }
}
