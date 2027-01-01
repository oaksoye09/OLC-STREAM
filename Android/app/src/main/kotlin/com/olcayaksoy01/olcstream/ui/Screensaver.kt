package com.olcayaksoy01.olcstream.ui
import android.graphics.Color
import android.graphics.Typeface
import android.os.Process
import android.service.dreams.DreamService
import android.util.Log
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import coil3.SingletonImageLoader
import coil3.asDrawable
import coil3.request.ImageRequest
import com.olcayaksoy01.olcstream.app
import com.olcayaksoy01.olcstream.core.Scene
import com.olcayaksoy01.olcstream.data.SceneryStore
import com.olcayaksoy01.olcstream.isSmall
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Televizyonun ekran koruyucusu: internetten her gün yenilenen resimler, saat ve hava.
 */
open class Screensaver : DreamService() {
    private val scope = MainScope()
    private lateinit var pictures: List<ImageView>
    private lateinit var box: LinearLayout
    private lateinit var clock: TextView
    private lateinit var date: TextView
    private lateinit var credit: TextView
    private var front = 0

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        isInteractive = false
        isFullscreen = true
        val unit = resources.displayMetrics.density
        fun label(size: Float, face: Typeface = Typeface.DEFAULT) = TextView(this).apply { setTextColor(Color.WHITE); textSize = size; typeface = face; setShadowLayer(8 * unit, 0f, unit, Color.BLACK) }
        pictures = List(2) { ImageView(this).apply { scaleType = ImageView.ScaleType.CENTER_CROP; alpha = 0f } }
        clock = label(64f, Typeface.create("sans-serif-light", Typeface.NORMAL)); date = label(20f); credit = label(12f).apply { alpha = 0.8f }
        box = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; addView(clock); addView(date) }
        setContentView(FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            pictures.forEach { addView(it, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT)) }
            val edge = (40 * unit).toInt()
            addView(box, FrameLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT, Gravity.BOTTOM or Gravity.START).apply { setMargins(edge, edge, edge, edge) })
            addView(credit, FrameLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT, Gravity.BOTTOM or Gravity.END).apply { setMargins(edge, edge, edge, edge) })
        })
    }

    override fun onDreamingStarted() {
        super.onDreamingStarted()
        scope.launch { while (true) { app.weather.refresh(); tell(); delay(15_000) } }
        scope.launch { show() }
    }

    private fun tell() {
        val now = Date()
        val turkish = Locale.forLanguageTag("tr")
        clock.text = SimpleDateFormat("HH:mm", Locale.ROOT).format(now)
        val state = app.weather.state.value
        val weather = state.weather?.takeIf { state.isOn }?.let { "${it.symbol} ${state.temperatureText}  ${it.summary}" }
        date.text = listOfNotNull(SimpleDateFormat("d MMMM EEEE", turkish).format(now), weather).joinToString("   ")
    }

    private suspend fun show() {
        val store = SceneryStore(this)
        withContext(Dispatchers.IO) { store.takeKeys(getExternalFilesDir(null)) }
        var shown = 0
        while (true) {
            val scenes = store.scenes()
            for (scene in scenes) if (open(scene)) {
                shown++
                if (shown == 1) Log.i("OlcStream", "Ekran koruyucu: ${scenes.size} resim")
                delay(20_000)
            }
            // Resim yoksa yalnızca saat durur, bağlantı gelince resimler başlar.
            if (shown == 0) delay(60_000)
        }
    }

    private suspend fun open(scene: Scene): Boolean {
        // 1 GB bellekli televizyonda resim ekranın yarı boyuyla açılır.
        val (width, height) = if (isSmall) 1280 to 720 else 1920 to 1080
        val image = SingletonImageLoader.get(this).execute(ImageRequest.Builder(this).data(scene.address).size(width, height).build()).image ?: return false
        val (old, new) = pictures[front] to pictures[1 - front]
        front = 1 - front
        new.setImageDrawable(image.asDrawable(resources))
        new.bringToFront(); box.bringToFront(); credit.bringToFront()
        // Yazı hep aynı yerde durup ekranda iz bırakmasın.
        box.animate().translationY(if (front == 0) 0f else -24 * resources.displayMetrics.density).setDuration(FADE).start()
        credit.text = listOf(scene.title, scene.credit).filter { it.isNotEmpty() }.joinToString("\n"); credit.gravity = Gravity.END
        new.animate().alpha(1f).setDuration(FADE).withEndAction { old.alpha = 0f; old.setImageDrawable(null) }.start()
        return true
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
        if (app.isScreensaver) Process.killProcess(Process.myPid())
    }

    companion object { private const val FADE = 1_500L; const val PROCESS = ":koruyucu" }
}

/**
 * Android 9 ve öncesi için aynı ekran koruyucu. Kendi işleminde çalışır, kapanınca biter: kanal ve film listeleri bunun için belleğe alınmaz.
 * Android 10'dan beri sistem ekran koruyucunun penceresini uygulamanın ana işleminde açar, ayrı işlemdeki orada kapanır.
 */
class LightScreensaver : Screensaver()
