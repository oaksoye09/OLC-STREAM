package com.olcayaksoy01.olcstream.ui

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.composed
import androidx.compose.foundation.border
import androidx.compose.ui.draw.alpha
import androidx.activity.compose.BackHandler
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.unit.round
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AspectRatio
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Forward10
import androidx.compose.material.icons.rounded.Fullscreen
import androidx.compose.material.icons.rounded.FullscreenExit
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PictureInPictureAlt
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Replay10
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.ProviderTitle
import com.olcayaksoy01.olcstream.player.PictureFit
import com.olcayaksoy01.olcstream.player.PlayState
import com.olcayaksoy01.olcstream.player.Playback
import com.olcayaksoy01.olcstream.player.Status
import kotlin.math.abs
import kotlinx.coroutines.delay

/**
 * Tam ekrana geçince görünümün Android'deki yeri eski kenar boşluğunda kalabiliyor. Sonradan açılan oynatıcının görüntüsü
 * o yere göre çizildiği için kayık durur, yer Compose'un çizdiği yerle eşitlenir.
 */
private fun align(view: View, place: LayoutCoordinates?) {
    if (place == null || !place.isAttached || !view.isAttachedToWindow) return
    val real = IntArray(2).also(view::getLocationInWindow)
    val wanted = place.positionInWindow().round()
    if (real[0] == wanted.x && real[1] == wanted.y) return
    Log.w("OlcStream", "görüntü yeri ${real[0]},${real[1]} yerine ${wanted.x},${wanted.y}")
    val holder = view.parent as? View ?: return
    holder.offsetLeftAndRight(wanted.x - real[0])
    holder.offsetTopAndBottom(wanted.y - real[1])
}

/** Görüntünün durduğu yer. Oynatıcı kendi görünümünü içine koyar. */
@Composable
fun VideoSurface(playback: Playback, modifier: Modifier) {
    val place = remember { arrayOfNulls<LayoutCoordinates>(1) }
    AndroidView(
        factory = { context ->
            FrameLayout(context).also {
                it.setBackgroundColor(android.graphics.Color.BLACK)
                it.setOnHierarchyChangeListener(object : ViewGroup.OnHierarchyChangeListener {
                    override fun onChildViewAdded(parent: View, child: View) { parent.post { align(parent, place[0]) } }
                    override fun onChildViewRemoved(parent: View, child: View) = Unit
                })
                playback.attach(it)
            }
        },
        modifier = modifier.onGloballyPositioned { place[0] = it }, onRelease = playback::detach)
}

internal fun clock(milliseconds: Long): String {
    val seconds = milliseconds / 1000
    val (hours, minutes) = seconds / 3600 to seconds / 60 % 60
    return if (hours > 0) "%d:%02d:%02d".format(hours, minutes, seconds % 60) else "%d:%02d".format(minutes, seconds % 60)
}

/** Film ve bölümler hep tam ekran oynar. */
@Composable
fun FullPlayer(app: OlcStreamApp, openWindow: (() -> Unit)?, onClose: () -> Unit) {
    PlayerFrame(app.playback, Modifier.fillMaxSize(), isFull = true, openWindow = openWindow, onClose = onClose)
}

/**
 * Görüntü ve üstündeki düğmeler. Canlıda `onStep` öteki kanala geçer (-1 önceki, 1 sonraki).
 * `onResize` tam ekranla küçük hâl arasında geçirir.
 */
@Composable
fun PlayerFrame(
    playback: Playback, modifier: Modifier, isFull: Boolean, openWindow: (() -> Unit)?, onClose: () -> Unit,
    onResize: (() -> Unit)? = null, onStep: ((Int) -> Unit)? = null, programme: String? = null,
) {
    val state by playback.state.collectAsStateWithLifecycle()
    var showsControls by remember { mutableStateOf(true) }
    var touches by remember { mutableIntStateOf(0) }
    var showsOptions by remember { mutableStateOf(false) }
    val step by rememberUpdatedState(onStep)
    val current by rememberUpdatedState(state)
    val focus = remember { FocusRequester() }
    val pauseFocus = remember { FocusRequester() }
    val isTv = LocalIsTv.current
    // Kumanda düğmelerin arasında geziyor. Değilken oklar kanal değiştirir ve sarar.
    var isInControls by remember { mutableStateOf(false) }

    LaunchedEffect(showsControls, touches, state.status, showsOptions) {
        if (showsControls && state.status == Status.Playing && !showsOptions) { delay(if (isInControls) 8_000 else 4_000); showsControls = false; isInControls = false }
    }
    // Kanal değişince adı bir süre görünür.
    LaunchedEffect(state.item?.id, isFull) { showsControls = true }
    LaunchedEffect(isFull) { isInControls = false }
    LaunchedEffect(isFull, isInControls, showsOptions) {
        if (isFull && !showsOptions) runCatching { (if (isInControls) pauseFocus else focus).requestFocus() }
    }
    BackHandler(isFull && isInControls) { isInControls = false; showsControls = false }

    fun enterControls() { showsControls = true; isInControls = true }

    Box(
        modifier.background(Color.Black)
            .onPreviewKeyEvent { event ->
                touches++
                // Geri tuşu düğmeleri kapatır. Burada karşılanmazsa Compose yalnızca odağı düğmeden çıkarır.
                if (isFull && isInControls && event.key == Key.Back) {
                    if (event.type == KeyEventType.KeyUp) { isInControls = false; showsControls = false }
                    return@onPreviewKeyEvent true
                }
                if (!isFull || event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (event.key) {
                    Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> { playback.togglePause(); showsControls = true; return@onPreviewKeyEvent true }
                    Key.ChannelUp, Key.MediaNext -> step?.let { it(1); return@onPreviewKeyEvent true }
                    Key.ChannelDown, Key.MediaPrevious -> step?.let { it(-1); return@onPreviewKeyEvent true }
                    Key.MediaFastForward, Key.MediaRewind -> if (!current.isLive) {
                        playback.skip(if (event.key == Key.MediaRewind) -30_000 else 30_000)
                        showsControls = true
                        return@onPreviewKeyEvent true
                    }
                    Key.Menu, Key.Info -> { showsOptions = true; return@onPreviewKeyEvent true }
                }
                if (isInControls) return@onPreviewKeyEvent false
                when (event.key) {
                    Key.DirectionUp -> step?.invoke(-1) ?: enterControls()
                    Key.DirectionDown -> step?.invoke(1) ?: enterControls()
                    Key.DirectionLeft, Key.DirectionRight -> if (current.isLive) enterControls() else {
                        playback.skip(if (event.key == Key.DirectionLeft) -10_000 else 10_000)
                        showsControls = true
                    }
                    Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> if (current.status == Status.Failed) playback.retry() else enterControls()
                    else -> return@onPreviewKeyEvent false
                }
                true
            }
            .focusRequester(focus).focusable(isFull),
        contentAlignment = Alignment.Center) {
        VideoSurface(playback, Modifier.fillMaxSize())
        // Dokunmalar görüntünün üstündeki bu katmanda karşılanır.
        Box(
            Modifier.fillMaxSize()
                .pointerInput(Unit) {
                    detectTapGestures(
                        onDoubleTap = { place ->
                            if (!current.isLive) playback.skip(if (place.x < size.width / 2) -10_000 else 10_000)
                            else onResize?.invoke()
                        },
                        onTap = { showsControls = !showsControls })
                }
                .then(if (isFull && onStep != null) Modifier.pointerInput(Unit) {
                    var distance = 0f
                    detectVerticalDragGestures(
                        onDragStart = { distance = 0f },
                        onDragEnd = { if (abs(distance) > 80.dp.toPx()) step?.invoke(if (distance < 0) 1 else -1) },
                    ) { _, amount -> distance += amount }
                } else Modifier))
        if (state.status == Status.Loading) CircularProgressIndicator(color = Color.White)
        if (state.status == Status.Failed) Column(
            Modifier.padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(state.message.orEmpty(), color = Color.White, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center)
            Button(playback::retry, Modifier.tvFocus(CircleShape)) { Text("Yeniden dene") }
        }
        // Televizyonda küçük görüntünün üstünde düğme durmaz, açık kanala bir daha basınca tam ekran olur.
        AnimatedVisibility((showsControls || state.status == Status.Failed) && (isFull || !isTv), Modifier.fillMaxSize(), enter = fadeIn(), exit = fadeOut()) {
            Controls(playback, state, isFull, programme, openWindow, onClose, onResize, onStep, pauseFocus, { showsOptions = true }) { touches++ }
        }
    }
    if (showsOptions) OptionsSheet(playback, state) { showsOptions = false }
}

@Composable
private fun Controls(
    playback: Playback, state: PlayState, isFull: Boolean, programme: String?, openWindow: (() -> Unit)?, onClose: () -> Unit,
    onResize: (() -> Unit)?, onStep: ((Int) -> Unit)?, pauseFocus: FocusRequester, openOptions: () -> Unit, touch: () -> Unit,
) {
    val shade = Color.Black.copy(alpha = 0.65f)
    Column(
        Modifier.fillMaxSize().background(Brush.verticalGradient(0f to shade, 0.35f to Color.Transparent, 0.65f to Color.Transparent, 1f to shade))
            .then(if (isFull) Modifier.windowInsetsPadding(WindowInsets.displayCutout).padding(horizontal = if (LocalIsTv.current) 32.dp else 12.dp, vertical = if (LocalIsTv.current) 20.dp else 8.dp) else Modifier.padding(4.dp)),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (isFull) PlayerButton(Icons.AutoMirrored.Rounded.ArrowBack, "Kapat") { if (onResize != null) onResize() else onClose() }
            Column(Modifier.weight(1f).padding(horizontal = 8.dp)) {
                if (isFull) {
                    val name = state.item?.name.orEmpty()
                    Text(
                        if (state.isLive) name else remember(name) { ProviderTitle.of(name).name }, color = Color.White, fontSize = 18.sp,
                        fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    val detail = state.subtitle ?: programme
                    if (detail != null) Text(detail, color = Color.White.copy(alpha = 0.8f), fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (openWindow != null && state.status != Status.Failed) PlayerButton(Icons.Rounded.PictureInPictureAlt, "Küçük pencere", openWindow)
            PlayerButton(Icons.Rounded.AspectRatio, "Görüntü oranı: ${state.fit.title}") {
                touch()
                playback.setFit(PictureFit.entries[(state.fit.ordinal + 1) % PictureFit.entries.size])
            }
            PlayerButton(Icons.Rounded.Tune, "Seçenekler", openOptions)
        }
        Row(Modifier.weight(1f).fillMaxWidth(), Arrangement.spacedBy(28.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            if (state.status == Status.Failed) return@Row
            // Küçük hâlde alttaki liste yeter, kanal düğmeleri yalnızca tam ekranda durur.
            if (isFull && onStep != null) PlayerButton(Icons.Rounded.SkipPrevious, "Önceki kanal", large = true) { touch(); onStep(-1) }
            if (!state.isLive) PlayerButton(Icons.Rounded.Replay10, "10 saniye geri", large = true) { touch(); playback.skip(-10_000) }
            // Yüklenirken simgesi görünmez ama yeri durur, yoksa kumanda boşta kalır.
            val isLoading = state.status == Status.Loading
            PlayerButton(
                if (state.status == Status.Paused) Icons.Rounded.PlayArrow else Icons.Rounded.Pause,
                if (state.status == Status.Paused) "Oynat" else "Duraklat", large = true,
                Modifier.focusRequester(pauseFocus).alpha(if (isLoading) 0f else 1f)) { touch(); if (!isLoading) playback.togglePause() }
            if (!state.isLive) PlayerButton(Icons.Rounded.Forward10, "10 saniye ileri", large = true) { touch(); playback.skip(10_000) }
            if (isFull && onStep != null) PlayerButton(Icons.Rounded.SkipNext, "Sonraki kanal", large = true) { touch(); onStep(1) }
            if (!state.isLive && playback.nextEpisode != null) PlayerButton(Icons.Rounded.SkipNext, "Sonraki bölüm", large = true, onClick = playback::playNextEpisode)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (state.isLive) {
                val facts = listOfNotNull(
                    state.sources.getOrNull(state.source)?.label?.ifEmpty { null }, state.resolution.ifEmpty { null }, state.engine.ifEmpty { null },
                    state.fit.title.takeIf { state.fit != PictureFit.Fit })
                Text(
                    facts.joinToString("  ·  "), Modifier.weight(1f).padding(horizontal = 8.dp), color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp, maxLines = 1,
                    overflow = TextOverflow.Ellipsis)
            } else {
                TimeLine(playback, Modifier.weight(1f), touch)
            }
            if (onResize != null) PlayerButton(if (isFull) Icons.Rounded.FullscreenExit else Icons.Rounded.Fullscreen, if (isFull) "Küçült" else "Tam ekran", onClick = onResize)
        }
    }
}

@Composable
private fun TimeLine(playback: Playback, modifier: Modifier, touch: () -> Unit) {
    val time by playback.time.collectAsStateWithLifecycle()
    val (position, duration) = time
    var dragged by remember { mutableFloatStateOf(-1f) }
    val shown = if (dragged >= 0) (dragged * duration).toLong() else position
    Row(modifier.padding(horizontal = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(clock(shown), color = Color.White, fontSize = 13.sp)
        Slider(
            value = if (dragged >= 0) dragged else if (duration > 0) (position.toFloat() / duration).coerceIn(0f, 1f) else 0f,
            onValueChange = { dragged = it; touch() }, onValueChangeFinished = { playback.seek((dragged * duration).toLong()); dragged = -1f },
            modifier = Modifier.weight(1f), enabled = duration > 0)
        Text(if (duration > 0) "-" + clock(duration - shown) else "", color = Color.White, fontSize = 13.sp)
    }
}

@Composable
private fun PlayerButton(icon: ImageVector, label: String, onClick: () -> Unit) = PlayerButton(icon, label, large = false, onClick = onClick)

@Composable
private fun PlayerButton(icon: ImageVector, label: String, large: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        modifier.size(if (large) 60.dp else 46.dp).clip(CircleShape).then(if (large) Modifier.background(Color.Black.copy(alpha = 0.35f)) else Modifier)
            .playerFocus().tap(CircleShape, onClick = onClick), Alignment.Center) {
        Icon(icon, label, Modifier.size(if (large) 38.dp else 26.dp), tint = Color.White)
    }
}

/** Görüntünün üstünde kumandanın durduğu düğme beyaz zeminle belli olur. */
private fun Modifier.playerFocus() = composed {
    var isFocused by remember { mutableStateOf(false) }
    onFocusChanged { isFocused = it.hasFocus }.then(if (isFocused && LocalIsTv.current) Modifier.background(Color.White.copy(alpha = 0.3f), CircleShape).border(3.dp, Color.White, CircleShape) else Modifier)
}

/** Yayının geldiği hesap, ses, altyazı ve görüntü oranı. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun OptionsSheet(playback: Playback, state: PlayState, onClose: () -> Unit) {
    ModalBottomSheet(onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        // Listeler ancak yayın açılınca belli olur, sayfa açıkken de yenilenir.
        val (audio, text) = remember(state.tracks, state.status) { playback.audioTracks to playback.textTracks }
        val focus = remember { PageFocus() }
        CompositionLocalProvider(LocalPageFocus provides focus) { Column(Modifier.verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (state.sources.size > 1) {
                OptionTitle("Yayının geldiği hesap")
                state.sources.forEachIndexed { index, source -> Option(source.label.ifEmpty { "Yayın ${index + 1}" }, index == state.source) { playback.chooseSource(index); onClose() } }
            }
            if (audio.size > 1) {
                OptionTitle("Ses")
                for (track in audio) Option(track.label, track.isSelected) { playback.selectAudio(track.id) }
            }
            if (text.isNotEmpty()) {
                OptionTitle("Altyazı")
                Option("Kapalı", text.none { it.isSelected }) { playback.selectText(null) }
                for (track in text) Option(track.label, track.isSelected) { playback.selectText(track.id) }
            }
            OptionTitle("Görüntü oranı")
            for (fit in PictureFit.entries) Option(fit.title, state.fit == fit, first = state.fit == fit) { playback.setFit(fit) }
            Text(
                listOf(state.engine, state.resolution).filter { it.isNotEmpty() }.joinToString("  ·  "), Modifier.padding(8.dp),
                color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 13.sp)
        } }
    }
}

@Composable
private fun OptionTitle(title: String) =
    Text(title, Modifier.padding(start = 4.dp, top = 12.dp, bottom = 2.dp), fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
fun Option(title: String, isSelected: Boolean, first: Boolean = false, onClick: () -> Unit) {
    FramedCard(isSelected = isSelected, onClick = onClick, first = first) {
        Text(title, Modifier.weight(1f))
        if (isSelected) Icon(Icons.Rounded.Check, "Seçili", tint = MaterialTheme.colorScheme.primary)
    }
}
