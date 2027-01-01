package com.olcayaksoy01.olcstream.ui
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil3.compose.AsyncImagePainter
import coil3.compose.rememberAsyncImagePainter
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.isSmall

private const val LENGTH = 2_800

/** Uygulama açılırken bir kez: televizyonda yeni eklenen filmin afişi, başında aile. Dokununca ya da bir tuşa basınca kapanır. */
@Composable
fun OpeningScene(app: OlcStreamApp, onEnd: () -> Unit) {
    val film = remember { app.opening }
    val look by app.library.look.collectAsStateWithLifecycle()
    val picture = painterResource(iconPictures[look.shownIcon] ?: iconPictures.getValue("mor"))
    val poster = film?.let { rememberAsyncImagePainter(it.second) }
    val time = remember { Animatable(0f) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() }; time.animateTo(1f, tween(if (app.isSmall) 1_800 else LENGTH, easing = LinearEasing)); onEnd() }
    val tint = MaterialTheme.colorScheme.primary
    val isReady = poster?.state?.collectAsStateWithLifecycle()?.value is AsyncImagePainter.State.Success
    BoxWithConstraints(
        Modifier.fillMaxSize().background(Color(0xFF12141C)).focusRequester(focus).onPreviewKeyEvent { onEnd(); true }.focusable().pointerInput(Unit) { detectTapGestures { onEnd() } }
            .alpha(((1f - time.value) * 9).coerceIn(0f, 1f))) {
        Canvas(Modifier.fillMaxSize()) {
            // Televizyondan geriye çekilir: başta ekranı kaplar, sonra odanın içinde kalır.
            val back = FastOutSlowInEasing.transform((time.value / 0.55f).coerceIn(0f, 1f))
            val unit = minOf(size.width / 400f, size.height / 420f) * (2.4f - 1.4f * back)
            val middle = Offset(size.width / 2, size.height / 2 - 60f * unit * back)
            val screen = Rect(middle - Offset(120f * unit, 68f * unit), Size(240f * unit, 136f * unit))
            drawCircle(Brush.radialGradient(listOf(tint.copy(alpha = 0.35f), Color.Transparent), middle, 260f * unit), 260f * unit, middle)
            drawRoundRect(Color(0xFF05060A), screen.topLeft - Offset(5f * unit, 5f * unit), Size(screen.width + 10f * unit, screen.height + 10f * unit), CornerRadius(8f * unit))
            drawRect(Color(0xFF1B1F2C), Offset(middle.x - 24f * unit, screen.bottom + 5f * unit), Size(48f * unit, 9f * unit))
            drawRoundRect(Color(0xFF262B3B), Offset(middle.x - 150f * unit, screen.bottom + 14f * unit), Size(300f * unit, 20f * unit), CornerRadius(5f * unit))
            clipRect(screen.left, screen.top, screen.right, screen.bottom) {
                drawRect(Brush.verticalGradient(listOf(tint, Color.Black), screen.top, screen.bottom), screen.topLeft, screen.size)
                val shows = time.value > 0.3f && isReady
                if (shows) {
                    // Afiş ekranda yavaşça yukarı kayar.
                    val height = screen.width * 1.5f
                    translate(screen.left, screen.top - (height - screen.height) * (0.15f + 0.3f * time.value)) { with(poster!!) { draw(Size(screen.width, height)) } }
                } else {
                    val side = 92f * unit
                    translate(middle.x - side / 2, middle.y - side / 2) { with(picture) { draw(Size(side, side)) } }
                }
            }
            // Koltukta oturan üç kişi, arkadan.
            val seat = screen.bottom + 108f * unit
            fun person(x: Float, scale: Float, color: Color) {
                val lift = if (time.value > 0.62f) kotlin.math.abs(kotlin.math.sin((time.value - 0.62f) * 22f)) * 7f * unit else 0f
                val head = Offset(middle.x + x * unit, seat - 46f * unit * scale - lift)
                drawCircle(color, 15f * unit * scale, head)
                drawRoundRect(color, Offset(head.x - 24f * unit * scale, head.y + 13f * unit * scale), Size(48f * unit * scale, 90f * unit), CornerRadius(20f * unit * scale))
            }
            person(-62f, 1f, Color(0xFF3A2F2A)); person(62f, 1.08f, Color(0xFF232838)); person(0f, 0.72f, Color(0xFF4A3A55))
            drawRoundRect(Color(0xFF6B2D3C), Offset(middle.x - 128f * unit, seat - 12f * unit), Size(256f * unit, 90f * unit), CornerRadius(18f * unit))
        }
        // Ad, geriye çekilmiş televizyonun hemen üstünde durur. Aşağıda koltuğun üstüne düşüyordu.
        film?.first?.let { name ->
            val unit = minOf(maxWidth / 400, maxHeight / 420)
            Box(Modifier.fillMaxWidth().height(maxHeight / 2 - unit * 133), Alignment.BottomCenter) {
                Text(name, Modifier.padding(horizontal = 24.dp, vertical = 12.dp).alpha(if (isReady && time.value > 0.5f) 1f else 0f), color = Color.White.copy(alpha = 0.9f), fontSize = 22.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}
