package com.olcayaksoy01.olcstream.ui
import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.imageLoader
import coil3.request.ImageRequest
import coil3.request.SuccessResult
import coil3.request.allowHardware
import coil3.size.Precision
import coil3.toBitmap
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.BoardLayout
import com.olcayaksoy01.olcstream.core.HomeDesign
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.Platform
import com.olcayaksoy01.olcstream.data.Look
import com.olcayaksoy01.olcstream.data.Settings
import com.olcayaksoy01.olcstream.data.shownName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Ana sayfanın bir rafı, hangi tasarımla çizileceğinden bağımsız. `page`: rafın tamamı. */
class HomeBlock(val id: String, val title: String, val items: List<MediaItem> = emptyList(), val platforms: List<Platform> = emptyList(), val page: Page)

private val BoxShape = RoundedCornerShape(22.dp)
private val Maroon = Color(0xFF4D142B)
private val CoverStart = Color(0xFF29121A)
private val StripGround = Color(0xFF0A0A0A)
private val PageColors = listOf(Maroon, Color(0xFF14294D), Color(0xFF123830), Color(0xFF331F54), Color(0xFF4D2B12))

/** Zemini koyu tasarımlar açık temada da açık renk yazıyla çizilir. */
@Composable
fun DesignTheme(design: HomeDesign, settings: Settings, look: Look, content: @Composable () -> Unit) = FixedTheme(if (design.isDark) true else null, settings, look, content)

@Composable
fun FixedTheme(isDark: Boolean?, settings: Settings, look: Look, content: @Composable () -> Unit) {
    if (isDark == null) { content(); return }
    val density = LocalDensity.current
    OlcTheme(settings, look, isDark) { CompositionLocalProvider(LocalDensity provides density, LocalContentColor provides if (isDark) Color.White else Color.Black, content = content) }
}

/** Sayfanın ilk zemini. Kapak ve Sayfa onu sonra değiştirir. */
@Composable
fun rememberGround(design: HomeDesign): MutableState<Color> {
    val plain = MaterialTheme.colorScheme.background
    return remember(design, plain) {
        mutableStateOf(when (design) { HomeDesign.Cover -> deep(CoverStart); HomeDesign.Pages -> PageColors[0]; HomeDesign.Strip -> StripGround; else -> plain })
    }
}

private fun deep(color: Color) = lerp(color, Color.Black, 0.35f)

/** Seçilen tasarımla ana sayfa. `rows`: standart görünümün rafları, Kapak'ta afişin altında durur. `extra`: eklenti ve TMDB sıraları. */
@Composable
fun HomeDesigned(
    app: OlcStreamApp, navigator: Navigator, design: HomeDesign, blocks: List<HomeBlock>, ground: MutableState<Color>, hasExtra: Boolean,
    top: LazyListScope.() -> Unit, rows: LazyListScope.() -> Unit, extra: LazyListScope.() -> Unit, modifier: Modifier,
) {
    LaunchedEffect(Unit) { app.platformIcons.refresh() }
    when (design) {
        HomeDesign.Cover -> Cover(navigator, blocks, ground, rows, extra, modifier)
        HomeDesign.Board -> Board(app, navigator, blocks, top, extra, modifier)
        HomeDesign.Strip -> Strip(app, navigator, blocks, top, extra, modifier)
        else -> Pages(app, navigator, blocks, ground, hasExtra, extra, modifier)
    }
}

/** Filmde afiş kartı doldurur, kanalda logo kırpılmadan sığar. */
@Composable
private fun BlockPicture(item: MediaItem, modifier: Modifier, shape: RoundedCornerShape) =
    Artwork(item.artwork, cleanName(item.shownName), modifier, if (item.kind == MediaKind.Live) ContentScale.Fit else ContentScale.Crop, shape = shape)

@Composable
private fun PlatformPicture(app: OlcStreamApp, platform: Platform, modifier: Modifier, shape: RoundedCornerShape) {
    val icons by app.platformIcons.urls.collectAsStateWithLifecycle()
    Artwork(icons[platform], platform.title, modifier, showsName = true, shape = shape)
}

/** Kaçıncı sayfada olunduğu. Sayfa çoksa yalnızca yakındakiler görünür. */
@Composable
private fun PageDots(count: Int, index: Int, modifier: Modifier = Modifier) {
    if (count < 2) return
    val first = maxOf(0, minOf(index - 3, count - 7))
    Row(modifier, Arrangement.spacedBy(6.dp)) {
        for (page in first until minOf(count, first + 7)) Box(Modifier.size(if (page == index) 18.dp else 6.dp, 6.dp).background(Color.White.copy(alpha = if (page == index) 1f else 0.4f), CircleShape))
    }
}

// Kapak: büyük afiş üstte, sayfanın geri kalanı o afişin renginde.

@Composable
private fun Cover(navigator: Navigator, blocks: List<HomeBlock>, ground: MutableState<Color>, rows: LazyListScope.() -> Unit, extra: LazyListScope.() -> Unit, modifier: Modifier) {
    // Kanalların büyük afişi olmaz.
    val covers = remember(blocks) { blocks.firstOrNull { block -> block.items.any { it.kind != MediaKind.Live } }?.items.orEmpty().filter { it.kind != MediaKind.Live && it.artwork != null }.take(8) }
    val isTv = LocalIsTv.current
    val row = rememberLazyListState()
    val index by remember { derivedStateOf { row.layoutInfo.run { visibleItemsInfo.minByOrNull { kotlin.math.abs(it.offset) }?.index ?: 0 } } }
    val current = covers.getOrNull(index)
    var tint by remember { mutableStateOf(CoverStart) }
    val context = LocalContext.current
    LaunchedEffect(current?.id) { current?.artwork?.let { url -> posterColor(context, url)?.let { tint = it; ground.value = deep(it) } } }
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (covers.isNotEmpty()) item("kapak") {
            BoxWithConstraints(contentAlignment = Alignment.BottomCenter) {
                val wide = maxWidth
                val tall = if (isTv) 340.dp else minOf(wide / 0.8f, 640.dp)
                LazyRow(state = row, flingBehavior = rememberSnapFlingBehavior(row)) {
                    itemsIndexed(covers, key = { _, item -> item.id }) { place, item ->
                        if (isTv) WideCover(item, Modifier.size(wide, tall), place == 0) { navigator.open(item) }
                        else TallCover(item, Modifier.size(wide, tall), ground.value) { navigator.open(item) }
                    }
                }
                PageDots(covers.size, index, Modifier.padding(bottom = 12.dp))
            }
        }
        rows()
        extra()
    }
}

@Composable
private fun OpenLabel() = Row(
    Modifier.background(Color.White, CircleShape).padding(horizontal = 28.dp, vertical = 11.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
    Icon(Icons.Rounded.PlayArrow, null, Modifier.size(22.dp), tint = Color.Black)
    Text("Aç", color = Color.Black, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
}

@Composable
private fun TallCover(item: MediaItem, modifier: Modifier, ground: Color, onOpen: () -> Unit) {
    Box(modifier.tap(RoundedCornerShape(0.dp), onClick = onOpen), Alignment.BottomCenter) {
        Artwork(item.artwork, cleanName(item.shownName), Modifier.fillMaxSize())
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to ground)))
        Column(Modifier.padding(start = 24.dp, end = 24.dp, bottom = 34.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
            Text(cleanName(item.shownName), color = Color.White, fontSize = 28.sp, lineHeight = 33.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            OpenLabel()
        }
    }
}

/** Televizyonda afiş yana sığmaz, sağda bütün durur. */
@Composable
private fun WideCover(item: MediaItem, modifier: Modifier, first: Boolean, onOpen: () -> Unit) {
    Row(modifier.padding(horizontal = 16.dp, vertical = 6.dp).tap(BoxShape, first = first, onClick = onOpen).padding(24.dp), Arrangement.spacedBy(28.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(18.dp)) {
            Text(cleanName(item.shownName), color = Color.White, fontSize = 36.sp, lineHeight = 42.sp, fontWeight = FontWeight.Bold, maxLines = 3, overflow = TextOverflow.Ellipsis)
            OpenLabel()
        }
        Artwork(item.artwork, cleanName(item.shownName), Modifier.height(270.dp).aspectRatio(2 / 3f), shape = PosterShape)
    }
}

/** Afişin genel rengi. Üstüne beyaz yazı gelebilsin diye koyultulur. */
internal suspend fun posterColor(context: android.content.Context, url: String): Color? = withContext(Dispatchers.Default) {
    val request = ImageRequest.Builder(context).data(url).size(40).precision(Precision.INEXACT).allowHardware(false).build()
    val picture = (context.imageLoader.execute(request) as? SuccessResult)?.image?.toBitmap() ?: return@withContext null
    val pixel = Bitmap.createScaledBitmap(Bitmap.createScaledBitmap(picture, 8, 8, true), 1, 1, true).getPixel(0, 0)
    val hsv = FloatArray(3).also { android.graphics.Color.colorToHSV(pixel, it) }
    // Siyah beyaz afişte renk uydurulmaz.
    if (hsv[1] >= 0.08f) hsv[1] = minOf(0.75f, hsv[1] * 1.5f)
    hsv[2] = (hsv[2] * 0.6f).coerceIn(0.14f, 0.3f)
    Color(android.graphics.Color.HSVToColor(hsv))
}

// Pano: her raf bir kutu, basınca rafın tamamı açılır.

@Composable
private fun Board(app: OlcStreamApp, navigator: Navigator, blocks: List<HomeBlock>, top: LazyListScope.() -> Unit, extra: LazyListScope.() -> Unit, modifier: Modifier) {
    val lines = remember(blocks.size) { BoardLayout.lines(blocks.size) }
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        top()
        for (line in lines) item("pano${line.start}") {
            Row(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp)) {
                line.styles.forEachIndexed { index, style ->
                    val block = blocks[line.start + index]
                    BoardBox(app, block, style, Modifier.weight(line.spans[index].toFloat()).height(if (BoardLayout.Style.Picture in line.styles) 210.dp else 164.dp), line.start + index == 0) { navigator.open(block.page) }
                }
            }
        }
        extra()
    }
}

@Composable
private fun BoardBox(app: OlcStreamApp, block: HomeBlock, style: BoardLayout.Style, modifier: Modifier, first: Boolean, onOpen: () -> Unit) {
    val (color, text) = when (style) {
        BoardLayout.Style.Picture -> Color.Black to Color.White
        BoardLayout.Style.Plain -> MaterialTheme.colorScheme.surfaceContainer to MaterialTheme.colorScheme.onSurface
        BoardLayout.Style.Green -> Color(0xFF215C40) to Color.White
        BoardLayout.Style.Yellow -> Color(0xFFF5CC59) to Color.Black
        BoardLayout.Style.Pink -> Color(0xFFD14D8F) to Color.White
        BoardLayout.Style.Indigo -> Color(0xFF4736C9) to Color.White
    }
    val big = if (style == BoardLayout.Style.Picture) block.items.firstOrNull() else null
    Box(modifier.background(color, BoxShape).tap(BoxShape, first = first, onClick = onOpen)) {
        if (big != null) {
            BlockPicture(big, Modifier.fillMaxSize(), BoxShape)
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.7f), 0.55f to Color.Transparent), BoxShape))
        } else Row(Modifier.align(Alignment.BottomEnd).padding(10.dp), Arrangement.spacedBy((-14).dp), Alignment.Bottom) {
            for (platform in block.platforms.take(2)) PlatformPicture(app, platform, Modifier.size(46.dp), RoundedCornerShape(11.dp))
            for (item in block.items.take(2)) BlockPicture(item, Modifier.size(46.dp, if (item.kind == MediaKind.Live) 46.dp else 68.dp), RoundedCornerShape(9.dp))
        }
        Text(block.title, Modifier.padding(12.dp), color = text, fontSize = 17.sp, lineHeight = 21.sp, fontWeight = FontWeight.SemiBold, maxLines = 3, overflow = TextOverflow.Ellipsis)
    }
}

// Sayfa: her sayfada bir raf, içindekiler büyük kartlarla.

@Composable
private fun Pages(app: OlcStreamApp, navigator: Navigator, blocks: List<HomeBlock>, ground: MutableState<Color>, hasExtra: Boolean, extra: LazyListScope.() -> Unit, modifier: Modifier) {
    val count = blocks.size + if (hasExtra) 1 else 0
    if (count == 0) return
    val isTv = LocalIsTv.current
    var chosen by rememberSaveable { mutableIntStateOf(0) }
    val pager = rememberPagerState(chosen.coerceIn(0, count - 1)) { count }
    val index = (if (isTv) chosen else pager.currentPage).coerceIn(0, count - 1)
    val scope = rememberCoroutineScope()
    val tabs = rememberLazyListState()
    LaunchedEffect(index) {
        ground.value = PageColors[index % PageColors.size]
        if (!isTv) { chosen = index; tabs.animateScrollToItem(maxOf(0, index - 1)) }
    }
    @Composable fun Shown(place: Int) {
        if (place < blocks.size) BigShelf(app, navigator, blocks[place], Modifier.fillMaxSize())
        else LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(14.dp), content = extra)
    }
    Column(modifier, Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
        LazyRow(Modifier.fillMaxWidth(), tabs, PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(count) { place ->
                val isShown = place == index
                Text(
                    blocks.getOrNull(place)?.title ?: "Öneriler",
                    Modifier.background(Color.White.copy(alpha = if (isShown) 1f else 0.18f), CircleShape).tap(CircleShape, first = place == 0) { if (isTv) chosen = place else scope.launch { pager.animateScrollToPage(place) } }
                        .semantics { selected = isShown }.padding(horizontal = 16.dp, vertical = 9.dp),
                    color = if (isShown) Color.Black else Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
        if (isTv) Box(Modifier.weight(1f)) { androidx.compose.runtime.key(index) { Shown(index) } } else HorizontalPager(pager, Modifier.weight(1f)) { Shown(it) }
        PageDots(count, index, Modifier.padding(bottom = 8.dp))
    }
}

@Composable
private fun BigShelf(app: OlcStreamApp, navigator: Navigator, block: HomeBlock, modifier: Modifier) {
    val isTv = LocalIsTv.current
    val shown = growing(block.items.size, 2, isReturning = false, key = block.id)
    LazyVerticalGrid(
        GridCells.Adaptive(if (isTv) 176.dp else 150.dp), modifier, contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        itemsIndexed(block.items.take(shown), key = { _, item -> item.id }, span = { index, _ -> GridItemSpan(if (index == 0 && !isTv) maxLineSpan else 1) }) { index, item ->
            val isLive = item.kind == MediaKind.Live
            BigCard(item, Modifier.aspectRatio(if (index == 0 && !isTv) { if (isLive) 1.5f else 0.85f } else if (isLive) 1.2f else 2 / 3f)) { navigator.open(item) }
        }
        items(block.platforms.size) { index ->
            val platform = block.platforms[index]
            PlatformPicture(app, platform, Modifier.aspectRatio(1f).tap(BoxShape) { navigator.open(Page.PlatformPage(platform)) }, BoxShape)
        }
        if (block.items.isNotEmpty() && shown == block.items.size) item(span = { GridItemSpan(maxLineSpan) }) { Box(contentAlignment = Alignment.Center) { All { navigator.open(block.page) } } }
    }
}

@Composable
private fun All(onClick: () -> Unit) =
    Text("Tümü", Modifier.background(Color.White.copy(alpha = 0.14f), CircleShape).tap(CircleShape, onClick = onClick).padding(horizontal = 18.dp, vertical = 8.dp), fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1)

@Composable
private fun BigCard(item: MediaItem, modifier: Modifier, onOpen: () -> Unit) {
    Box(modifier.tap(BoxShape, onClick = onOpen), Alignment.BottomStart) {
        BlockPicture(item, Modifier.fillMaxSize(), BoxShape)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.85f)), BoxShape))
        Text(cleanName(item.shownName), Modifier.padding(12.dp), color = Color.White, fontSize = 16.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

// Şerit: raflar ince durur, dokunulan büyür.

@Composable
private fun Strip(app: OlcStreamApp, navigator: Navigator, blocks: List<HomeBlock>, top: LazyListScope.() -> Unit, extra: LazyListScope.() -> Unit, modifier: Modifier) {
    var opened by rememberSaveable { mutableStateOf<String?>(null) }
    val open = if (blocks.any { it.id == opened }) opened else blocks.firstOrNull()?.id
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = 24.dp)) {
        top()
        itemsIndexed(blocks, key = { _, block -> "serit" + block.id }) { index, block ->
            val isOpen = block.id == open
            Column {
                // Başlık iki hâlde de aynı yerdedir, açılınca kumanda üstünde kalır.
                Column(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp).tap(first = index == 0) { if (isOpen) navigator.open(block.page) else opened = block.id }.padding(8.dp), Arrangement.spacedBy(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            block.title, Modifier.weight(1f), color = if (isOpen) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                            fontSize = if (isOpen) 22.sp else 15.sp, fontWeight = if (isOpen) FontWeight.Bold else FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (isOpen) Text("Tümü", fontSize = 15.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (!isOpen) LazyRow(Modifier.fillMaxWidth(), userScrollEnabled = false, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                        items(minOf(12, block.platforms.size)) { PlatformPicture(app, block.platforms[it], Modifier.size(34.dp, 46.dp), ThinShape) }
                        items(minOf(12, block.items.size)) { BlockPicture(block.items[it], Modifier.size(34.dp, 46.dp), ThinShape) }
                    }
                }
                if (isOpen) LazyRow(Modifier.padding(top = 4.dp, bottom = 14.dp), contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    items(block.platforms.size) { place -> block.platforms[place].let { platform -> PlatformPicture(app, platform, Modifier.size(150.dp).tap(BoxShape) { navigator.open(Page.PlatformPage(platform)) }, BoxShape) } }
                    itemsIndexed(block.items, key = { _, item -> item.id }) { _, item -> BigCard(item, Modifier.width(170.dp).aspectRatio(if (item.kind == MediaKind.Live) 1f else 0.72f)) { navigator.open(item) } }
                }
                Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).height(1.dp).background(Color.White.copy(alpha = 0.14f)))
            }
        }
        extra()
    }
}

private val ThinShape = RoundedCornerShape(7.dp)

@Composable
fun PlatformsScreen(app: OlcStreamApp, navigator: Navigator) {
    val movies by app.library.catalog(MediaKind.Movie).collectAsStateWithLifecycle()
    val series by app.library.catalog(MediaKind.Series).collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { app.platformIcons.refresh() }
    Column(Modifier.fillMaxSize()) {
        TopBar("Platformlar", navigator::back)
        BigShelf(app, navigator, HomeBlock("platformlar", "Platformlar", platforms = (movies.platforms.keys + series.platforms.keys).sortedBy { it.ordinal }, page = Page.Platforms), Modifier.weight(1f))
    }
}

// Tasarımın küçük çizimleriyle seçildiği sayfa.

internal val Blue = Brush.verticalGradient(listOf(Color(0xFF213873), Color(0xFF6187B8), Color(0xFF0F1A33)))
internal val Orange = Brush.verticalGradient(listOf(Color(0xFF521C33), Color(0xFFD16B40), Color(0xFF29121A)))

@Composable
fun HomeDesignScreen(app: OlcStreamApp, navigator: Navigator) {
    val look by app.library.look.collectAsStateWithLifecycle()
    DesignPicker(
        "Ana sayfa tasarımı", "Rafların hangileri olacağını ve sırasını Görünüm > Ana sayfa düzeni'nden seçersin. Bütün tasarımlar ona uyar.",
        HomeDesign.entries, look.home, { it.title }, { it.note }, navigator, { design -> app.library.updateLook { it.copy(home = design) } }) { HomeSketch(it) }
}

@Composable
fun <T> DesignPicker(title: String, footer: String, designs: List<T>, chosen: T, name: (T) -> String, note: (T) -> String, navigator: Navigator, choose: (T) -> Unit, sketch: @Composable (T) -> Unit) {
    val colors = MaterialTheme.colorScheme
    Column(Modifier.fillMaxSize()) {
        TopBar(title, navigator::back)
        LazyVerticalGrid(
            if (LocalIsTv.current) GridCells.Adaptive(210.dp) else GridCells.Fixed(2), Modifier.weight(1f), contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp), verticalArrangement = Arrangement.spacedBy(22.dp)) {
            itemsIndexed(designs) { index, design ->
                val isChosen = design == chosen
                Column(Modifier.tap(BoxShape, first = index == 0) { choose(design) }.semantics { selected = isChosen }.padding(4.dp), Arrangement.spacedBy(5.dp)) {
                    Box(Modifier.fillMaxWidth().aspectRatio(1.1f).clip(RoundedCornerShape(18.dp)).border(if (isChosen) 3.dp else 1.dp, if (isChosen) colors.primary else colors.outlineVariant, RoundedCornerShape(18.dp))) { sketch(design) }
                    Row(Modifier.padding(start = 8.dp, top = 4.dp, end = 8.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                        if (isChosen) Icon(Icons.Rounded.CheckCircle, "Seçili", Modifier.size(20.dp), tint = colors.primary)
                        Text(name(design), fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                    }
                    Text(note(design), Modifier.padding(start = 8.dp, end = 8.dp, bottom = 8.dp), fontSize = 14.sp, lineHeight = 18.sp, color = colors.onSurfaceVariant)
                }
            }
            item(span = { GridItemSpan(maxLineSpan) }) { Hint(footer) }
        }
    }
}

@Composable
private fun RowScope.Cell(brush: Brush, weight: Float = 1f, radius: Dp = 4.dp) = Spacer(Modifier.weight(weight).fillMaxSize().background(brush, RoundedCornerShape(radius)))
private fun gray(alpha: Float) = Brush.verticalGradient(listOf(Color.White.copy(alpha = alpha), Color.White.copy(alpha = alpha)))
private fun plain(color: Long) = Brush.verticalGradient(listOf(Color(color), Color(color)))

@Composable
private fun ColumnScope.Cells(count: Int, modifier: Modifier, alpha: Float = 0.16f) = Row(modifier.fillMaxWidth(), Arrangement.spacedBy(5.dp)) { repeat(count) { Cell(gray(alpha)) } }

@Composable
private fun HomeSketch(design: HomeDesign) {
    when (design) {
        HomeDesign.Standard -> Column(Modifier.fillMaxSize().background(Color.Black), Arrangement.spacedBy(7.dp)) {
            Spacer(Modifier.fillMaxWidth().weight(2f).background(Blue))
            Column(Modifier.weight(2f).padding(start = 8.dp, end = 8.dp, bottom = 7.dp), Arrangement.spacedBy(7.dp)) { Cells(5, Modifier.weight(1f)); Cells(5, Modifier.weight(1f)) }
        }
        HomeDesign.Cover -> Column(Modifier.fillMaxSize().background(Orange), Arrangement.spacedBy(10.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
            Spacer(Modifier.size(76.dp, 13.dp).background(Color.White, CircleShape))
            Column(Modifier.background(CoverStart, RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp)).padding(10.dp)) { Cells(4, Modifier.height(28.dp), 0.25f) }
        }
        HomeDesign.Board -> Column(Modifier.fillMaxSize().background(Color(0xFFD1D1D9)).padding(10.dp), Arrangement.spacedBy(6.dp)) {
            val white = plain(0xFFF7F7FA)
            Row(Modifier.weight(2f), Arrangement.spacedBy(6.dp)) { Cell(Blue, 2f, 9.dp); Cell(white, 1f, 9.dp) }
            Row(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { Cell(plain(0xFF215C40), 1f, 9.dp); Cell(plain(0xFFF5CC59), 1f, 9.dp); Cell(plain(0xFFD14D8F), 1f, 9.dp) }
            Row(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { Cell(white, 2f, 9.dp); Cell(plain(0xFF4736C9), 1f, 9.dp) }
        }
        HomeDesign.Pages -> Column(Modifier.fillMaxSize().background(Maroon).padding(10.dp), Arrangement.spacedBy(9.dp), Alignment.CenterHorizontally) {
            Row(Modifier.height(13.dp), Arrangement.spacedBy(8.dp)) { Cell(gray(1f), 1f, 7.dp); Cell(gray(0.25f), 1f, 7.dp) }
            Row(Modifier.weight(1f)) { Cell(Blue, 1f, 9.dp) }
            PageDots(5, 0)
        }
        HomeDesign.Strip -> Column(Modifier.fillMaxSize().background(StripGround).padding(10.dp), Arrangement.spacedBy(7.dp)) {
            Cells(9, Modifier.height(18.dp))
            Spacer(Modifier.size(52.dp, 8.dp).background(MaterialTheme.colorScheme.primary, CircleShape))
            Row(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) { Cell(Blue, 1f, 8.dp); Cell(Orange, 1f, 8.dp) }
            Cells(9, Modifier.height(18.dp))
        }
    }
}
