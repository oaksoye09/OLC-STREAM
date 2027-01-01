package com.olcayaksoy01.olcstream.player

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.view.PixelCopy
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import com.olcayaksoy01.olcstream.core.OffAir
import kotlin.coroutines.resume
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

/** Duran duyuru gösteren kanalları görüntüden tanır ve bir süre aklında tutar. */
class Stills {
    private val seen = HashMap<String, Long>()
    private var inARow = 0

    private fun now() = android.os.SystemClock.elapsedRealtime()

    /** Son on dakikada duran görüntü verdi. Kullanıcı ona yeniden girerse orada kalınır. */
    fun isKnown(id: String) = seen[id]?.let { now() - it < 10 * 60_000 } == true

    /** Geçilmeli mi. Bütün liste duruyorsa kanal kanal dolaşılmaz. */
    fun found(id: String): Boolean {
        seen[id] = now()
        return ++inARow <= 5
    }

    /** Görüntü beş saniye boyunca hiç değişmezse doğru. Oynayan yayında ilk bakışlarda biter. */
    suspend fun watch(playback: Playback): Boolean {
        repeat(2) {
            delay(500)
            val first = look(playback) ?: return@repeat
            var looks = 0
            while (looks < 5) {
                delay(900)
                if (!OffAir.isSame(first, look(playback) ?: break)) break
                looks++
            }
            if (looks == 5) return true
        }
        inARow = 0
        return false
    }

    private suspend fun look(playback: Playback): IntArray? {
        val view = playback.picture() ?: return null
        val bitmap = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val isTaken = when (view) {
            is TextureView -> view.isAvailable.also { if (it) view.getBitmap(bitmap) }
            is SurfaceView -> view.holder.surface.isValid && suspendCancellableCoroutine { answer ->
                try { PixelCopy.request(view, bitmap, { if (answer.isActive) answer.resume(it == PixelCopy.SUCCESS) }, Handler(Looper.getMainLooper())) }
                catch (_: IllegalArgumentException) { answer.resume(false) }
            }
            else -> false
        }
        if (!isTaken) return null
        return withContext(Dispatchers.Default) {
            OffAir.gray(IntArray(WIDTH * HEIGHT).also { bitmap.getPixels(it, 0, WIDTH, 0, 0, WIDTH, HEIGHT) }, WIDTH, HEIGHT)
        }
    }

    private companion object { const val WIDTH = 128; const val HEIGHT = 72 }
}

/** Oynatıcının görüntüyü çizdiği parça. Altyazı gibi üstteki küçük parçalar sayılmaz. */
internal fun View.picture(): View? = when (this) {
    is SurfaceView, is TextureView -> this
    is ViewGroup -> (0 until childCount).mapNotNull { getChildAt(it).takeIf { child -> child.visibility == View.VISIBLE }?.picture() }.maxByOrNull { it.width * it.height }
    else -> null
}
