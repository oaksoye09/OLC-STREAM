package com.olcayaksoy01.olcstream.ui
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.HourglassTop
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.ProviderTitle

val CardShape = RoundedCornerShape(18.dp)
val ChipShape = RoundedCornerShape(8.dp)
private val PosterShape = RoundedCornerShape(12.dp)

/** Dokunma ve televizyon kumandasıyla seçme. `first`: sayfa açılınca kumanda burada başlar. */
@OptIn(ExperimentalFoundationApi::class)
fun Modifier.tap(shape: Shape = CardShape, onLongClick: (() -> Unit)? = null, first: Boolean = false, onClick: () -> Unit) = composed {
    val source = remember { MutableInteractionSource() }
    tvFocus(shape, first).clip(shape)
        .combinedClickable(interactionSource = source, indication = ripple(), onLongClick = onLongClick, onClick = onClick)
}

/** Gri kutu, ince kenar. Seçili olan uygulamanın rengiyle çevrilir. */
@Composable
fun FramedCard(
    modifier: Modifier = Modifier, isSelected: Boolean = false, onLongClick: (() -> Unit)? = null, onClick: (() -> Unit)? = null,
    first: Boolean = false, content: @Composable RowScope.() -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val target = if (isSelected) colors.primary else colors.outlineVariant
    val edge = if (LocalIsTv.current) target else animateColorAsState(target, label = "kenar").value
    Row(
        modifier.fillMaxWidth().clip(CardShape).background(colors.surfaceContainer)
            .then(if (isSelected) Modifier.background(colors.primary.copy(alpha = 0.14f)) else Modifier)
            .border(if (isSelected) 1.5.dp else 1.dp, edge, CardShape)
            .then(if (onClick != null) Modifier.tap(CardShape, onLongClick, first, onClick) else Modifier)
            .heightIn(min = 56.dp).padding(horizontal = 14.dp, vertical = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically, content = content)
}

/** Kategori satırı: solda ad, sağda sayı. */
@Composable
fun CountRow(title: String, count: Int?, modifier: Modifier = Modifier, first: Boolean = false, onClick: () -> Unit) {
    FramedCard(modifier, onClick = onClick, first = first) {
        Text(title, Modifier.weight(1f), fontSize = 16.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (count != null) Text("$count", color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp)
        Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Resim yoksa ya da açılmazsa adın baş harfleri görünür. */
@Composable
fun Artwork(url: String?, name: String, modifier: Modifier, scale: ContentScale = ContentScale.Crop, showsName: Boolean = false) {
    var hasPicture by remember(url) { mutableStateOf(false) }
    Box(modifier.background(MaterialTheme.colorScheme.surfaceContainerHigh), contentAlignment = Alignment.Center) {
        if (!hasPicture) {
            val text = if (showsName) name else name.split(' ', ':', '|').filter { word -> word.any(Char::isLetterOrDigit) }.take(2).joinToString("") { it.take(1) }
            Text(
                text, Modifier.padding(6.dp), color = MaterialTheme.colorScheme.onSurfaceVariant, fontWeight = FontWeight.SemiBold,
                fontSize = if (showsName) 13.sp else 15.sp, textAlign = TextAlign.Center, maxLines = 4, overflow = TextOverflow.Ellipsis)
        }
        if (url != null) AsyncImage(url, null, Modifier.fillMaxSize(), contentScale = scale, onSuccess = { hasPicture = true })
    }
}

@Composable
fun ChannelLogo(url: String?, name: String, size: Dp = 46.dp) =
    Artwork(url, name, Modifier.size(size).clip(RoundedCornerShape(10.dp)).let { it }, ContentScale.Fit)

/** Arkada iş sürüyor. Televizyonda durur: dönen halka zayıf işlemciye bütün ekranı sürekli yeniden çizdirir. */
@Composable
fun Busy() {
    if (LocalIsTv.current) Icon(Icons.Rounded.HourglassTop, "Yenileniyor", Modifier.padding(12.dp).size(22.dp), MaterialTheme.colorScheme.onSurfaceVariant)
    else CircularProgressIndicator(Modifier.padding(12.dp).size(22.dp), strokeWidth = 2.dp)
}

/** Afiş kaydırdıkça yeniden kurulur, adı her seferinde baştan ayıklanmasın. */
private val titles = object : android.util.LruCache<String, ProviderTitle>(1_000) { override fun create(key: String) = ProviderTitle.of(key) }

@Composable
fun Poster(item: MediaItem, modifier: Modifier = Modifier, progress: Float? = null, subtitle: String? = null, onLongClick: (() -> Unit)? = null, first: Boolean = false, onClick: () -> Unit) {
    val title = remember(item.name) { titles.get(item.name) }
    Column(modifier.tap(PosterShape, onLongClick, first, onClick)) {
        Box {
            Artwork(item.artwork, title.name, Modifier.fillMaxWidth().aspectRatio(2 / 3f).clip(PosterShape), showsName = true)
            if (progress != null) LinearProgressIndicator(
                progress = { progress }, Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(6.dp).height(4.dp), trackColor = Color.Black.copy(alpha = 0.5f), drawStopIndicator = {})
        }
        Text(
            title.name, Modifier.padding(start = 2.dp, top = 6.dp), fontSize = 13.sp, lineHeight = 16.sp, maxLines = 2, minLines = 2, overflow = TextOverflow.Ellipsis)
        val detail = subtitle ?: title.year?.toString()
        Text(detail.orEmpty(), Modifier.padding(start = 2.dp, bottom = 4.dp), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
    }
}

@Composable
fun ShelfHeader(title: String, onMore: (() -> Unit)? = null, action: @Composable () -> Unit) =
    Row(Modifier.padding(end = 8.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.weight(1f)) { ShelfTitle(title, onMore) }; action() }

@Composable
fun ShelfTitle(title: String, onMore: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp).then(if (onMore != null) Modifier.tap(RoundedCornerShape(8.dp), onClick = onMore) else Modifier).padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(title, fontSize = 19.sp, fontWeight = FontWeight.Bold)
        if (onMore != null) Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Televizyonda uzun sıralar ilk açılışta her karede biraz daha kurulur, hepsi tek karede ekranı dondururdu. Geri dönülen sayfada yer kaybolmasın diye hemen tamdır. */
@Composable
fun growing(size: Int, start: Int, isReturning: Boolean): Int {
    if (!LocalIsTv.current) return size
    var shown by remember { mutableIntStateOf(if (isReturning) Int.MAX_VALUE else start) }
    LaunchedEffect(Unit) { while (shown < 40) { withFrameNanos { }; shown++ }; shown = Int.MAX_VALUE }
    return minOf(size, shown)
}

@Composable
fun PosterShelf(title: String, list: List<MediaItem>, onMore: (() -> Unit)? = null, first: Boolean = false, onOpen: (MediaItem) -> Unit) {
    if (list.isEmpty()) return
    val row = rememberLazyListState()
    val shown = growing(minOf(list.size, 30), 1, row.firstVisibleItemIndex > 0)
    // Başa eklenen yeniler solda gizli kalmasın.
    val top = remember { arrayOf(list.first().id) }
    // Kumandanın üstünde durduğu afiş ekrandan çıkarılmaz.
    val hasFocus = remember { booleanArrayOf(false) }
    if (top[0] != list.first().id) { top[0] = list.first().id; if (row.firstVisibleItemIndex == 0 && !hasFocus[0]) SideEffect { row.requestScrollToItem(0) } }
    Column {
        ShelfTitle(title, onMore)
        LazyRow(Modifier.onFocusChanged { hasFocus[0] = it.hasFocus }, state = row, contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            itemsIndexed(list.take(shown), key = { _, item -> item.id }) { index, item -> Poster(item, Modifier.width(LocalLook.current.posters.width.dp), first = first && index == 0) { onOpen(item) } }
        }
    }
}

/** Sayfa başlığı. Alt sayfalarda solda geri düğmesi bulunur. */
@Composable
fun TopBar(title: String, onBack: (() -> Unit)? = null, actions: @Composable RowScope.() -> Unit = {}) {
    Row(
        Modifier.fillMaxWidth().statusBarsPadding().heightIn(min = 56.dp).padding(start = if (onBack == null) 16.dp else 4.dp, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        if (onBack != null) BarButton(Icons.AutoMirrored.Rounded.ArrowBack, "Geri", onClick = onBack)
        Text(title, Modifier.weight(1f).padding(vertical = 8.dp), fontSize = if (onBack == null) 26.sp else 19.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        actions()
    }
}

@Composable
fun BarButton(icon: ImageVector, label: String, modifier: Modifier = Modifier, tint: Color = LocalContentColor.current, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    IconButton(onClick, modifier.tvFocus(RoundedCornerShape(50)), interactionSource = source) {
        Icon(icon, label, tint = tint)
    }
}

@Composable
fun Notice(icon: ImageVector, title: String, text: String?, modifier: Modifier = Modifier, button: String? = null, onClick: () -> Unit = {}) {
    Column(
        modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterVertically)) {
        Icon(icon, null, Modifier.size(52.dp), tint = MaterialTheme.colorScheme.primary)
        Text(title, fontSize = 20.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        if (text != null) Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        if (button != null) Button(onClick, Modifier.padding(top = 6.dp).tvFocus(RoundedCornerShape(50), first = true)) { Text(button) }
    }
}
