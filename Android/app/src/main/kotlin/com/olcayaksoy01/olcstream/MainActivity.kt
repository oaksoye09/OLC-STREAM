package com.olcayaksoy01.olcstream

import com.olcayaksoy01.olcstream.core.tr

import com.olcayaksoy01.olcstream.core.AppLanguage
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.util.Rational
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.olcayaksoy01.olcstream.core.Pace
import com.olcayaksoy01.olcstream.data.AppIcon
import com.olcayaksoy01.olcstream.data.IconMenu
import com.olcayaksoy01.olcstream.data.Notifier
import com.olcayaksoy01.olcstream.player.Status
import com.olcayaksoy01.olcstream.ui.IdleScreen
import com.olcayaksoy01.olcstream.ui.LocalIsTv
import com.olcayaksoy01.olcstream.ui.Navigator
import com.olcayaksoy01.olcstream.ui.OlcTheme
import com.olcayaksoy01.olcstream.ui.OpeningScene
import com.olcayaksoy01.olcstream.ui.Root
import com.olcayaksoy01.olcstream.ui.isDark
import com.olcayaksoy01.olcstream.ui.isTelevision
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val navigator by lazy { Navigator(app.playback) }
    private var isInWindow by mutableStateOf(false)
    private var showsOpening by mutableStateOf(false)
    private val isTelevision by lazy { isTelevision() }
    // Televizyonda küçük pencere açılmaz, ana ekrana dönünce yayın kapanır.
    private val hasPictureInPicture by lazy {
        !isTelevision && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(Notifier.LINK)?.let { navigator.link = it }
    }

    private val outside = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { app.playback.outside.returned(it.resultCode, it.data) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        app.playback.outside.launcher = { outside.launch(it) }
        if (isTelevision()) lifecycleScope.launch(Dispatchers.IO) { (application as OlcStreamApp).scenery.takeKeys(getExternalFilesDir(null)) }
        // Ekran dönünce yerinde duran bellekteki sayfa bozulmaz.
        if (savedInstanceState != null && !wasOpened) navigator.restore(savedInstanceState.getString(TAB))
        if (savedInstanceState == null) intent.getStringExtra(Notifier.LINK)?.let { navigator.link = it }
        // YouTube'dayken kapanmışsa kamera sayfasına dönülür, animasyon beklenmez.
        val left = (application as OlcStreamApp).leftPlace?.takeIf { navigator.link == null && !wasOpened }
        left?.let(navigator::openSaved)
        if (com.olcayaksoy01.olcstream.data.Reset.wasDone(this)) android.widget.Toast.makeText(this, tr("Ayarlar ilk haline döndü."), android.widget.Toast.LENGTH_LONG).show()
        // Bildirimden gelen beklemez, cihazda animasyonlar kapalıysa da gösterilmez.
        showsOpening = left == null && savedInstanceState == null && !wasOpened && navigator.link == null && app.library.look.value.opensWithFilm &&
            android.provider.Settings.Global.getFloat(contentResolver, android.provider.Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0
        wasOpened = true
        if (app.library.settings.value.isTv ?: isTelevision) lifecycleScope.launch { repeatOnLifecycle(Lifecycle.State.RESUMED) { watchIdle() } }
        app.notifier.arm()
        app.notifier.schedule()
        setContent {
            val settings by app.library.settings.collectAsStateWithLifecycle()
            val look by app.library.look.collectAsStateWithLifecycle()
            val isDark = settings.isDark(look)
            SideEffect {
                val bars = if (isDark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT) else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
                enableEdgeToEdge(bars, bars)
            }
            OlcTheme(settings, look, isDark) {
                // Kaydırılan her liste bunu sorar, yanıtı her seferinde sistemden sorulup bulunuyordu.
                // Arapça sağdan sola dizilir. Televizyonda kumandanın sağ ve sol tuşları şaşmasın diye yerleşim değişmez.
                val isTv = settings.isTv ?: isTelevision
                val direction = if (AppLanguage.current.isRightToLeft && !isTv) androidx.compose.ui.unit.LayoutDirection.Rtl else androidx.compose.ui.unit.LayoutDirection.Ltr
                CompositionLocalProvider(androidx.compose.ui.platform.LocalLayoutDirection provides direction, LocalIsTv provides isTv, LocalBringIntoViewSpec provides LocalBringIntoViewSpec.current) {
                    Root(app, navigator, isInWindow, if (hasPictureInPicture) ::enterWindow else null)
                    if (showsOpening) OpeningScene(app) { showsOpening = false }
                }
            }
        }
        // Android 12 ve sonrasında ana ekrana dönünce küçük pencere kendiliğinden açılır.
        if (hasPictureInPicture && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) lifecycleScope.launch {
            app.playback.state.collect { setPictureInPictureParams(windowParams(opensItself = it.status == Status.Playing && app.library.options.value.window)) }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(TAB, navigator.tab.name)
    }

    private companion object { const val TAB = "sekme"; /** Animasyon uygulama bellekte durdukça bir kez oynar. */ var wasOpened = false }

    private fun windowParams(opensItself: Boolean = false): PictureInPictureParams {
        val size = app.playback.state.value.resolution.split('x').mapNotNull { it.toIntOrNull() }
        // Android yalnızca 1:2.39 ile 2.39:1 arasındaki oranları kabul eder.
        val ratio = if (size.size == 2 && size[1] > 0 && size[0].toFloat() / size[1] in 0.45f..2.35f) Rational(size[0], size[1]) else Rational(16, 9)
        return PictureInPictureParams.Builder().setAspectRatio(ratio)
            .apply { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) setAutoEnterEnabled(opensItself) }.build()
    }

    private fun enterWindow() { if (hasPictureInPicture) enterPictureInPictureMode(windowParams()) }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S && app.playback.state.value.status == Status.Playing && app.library.options.value.window) enterWindow()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        isInWindow = isInPictureInPictureMode
    }

    override fun onStart() {
        super.onStart()
        AppIcon.isOpen = true
        app.playback.enterForeground()
        if (isSmall) Pace.touchedAt = System.nanoTime()
        app.library.expireRecents()
        app.library.refreshIfStale()
        app.extras.entered()
        if ((app.library.settings.value.isTv ?: isTelevision) && app.library.look.value.receives) app.receiver.start()
    }

    override fun onStop() {
        super.onStop()
        // Küçük pencere kapatılınca da buraya gelinir, ses arkada kalmaz.
        if (!isChangingConfigurations) {
            app.playback.enterBackground()
            app.preview.stop()
            app.extras.left()
            // Kendiliğinden başlayan radyo televizyonun ana ekranında sürmez.
            if (isTelevision() && app.radio.isAutomatic) app.radio.stop()
            if (app.library.settings.value.isTv ?: isTelevision) app.receiver.close()
            app.tvHome.send()
            AppIcon.isOpen = false
            AppIcon.settle(app)
            IconMenu.publish(app)
            app.backup.refreshIfOn()
        }
    }

    private var touchedAt = 0L
    private var idle: IdleScreen? = null

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        touchedAt = SystemClock.elapsedRealtime()
        if (isSmall) Pace.touchedAt = System.nanoTime()
        return super.dispatchKeyEvent(event)
    }

    override fun onUserInteraction() {
        super.onUserInteraction()
        touchedAt = SystemClock.elapsedRealtime()
    }

    /** Ekran koruyucuyu hemen açar. `isDark`: simsiyah ekran. */
    fun rest(isDark: Boolean = false) {
        if (idle != null) return
        app.isResting.value = true
        idle = IdleScreen(this, app, isDark) { idle = null; app.isResting.value = false; touchedAt = SystemClock.elapsedRealtime() }.also { it.show() }
    }

    /** Ekranda yayın yokken boşta kalınırsa ekran koruyucuyu açar, telefondan yayın gönderilirse kapatır. */
    private suspend fun watchIdle() {
        touchedAt = SystemClock.elapsedRealtime()
        // Denemede beş dakika beklenmesin diye adb ile kısaltılabilir.
        val limit = try { Settings.Global.getInt(contentResolver, "olcstream_bosta", 300) } catch (_: SecurityException) { 300 } * 1000L
        try {
            while (true) {
                delay(2_000)
                val isOn = app.playback.state.value.isOn
                if (isOn) { touchedAt = SystemClock.elapsedRealtime(); idle?.dismiss() }
                else if (idle == null && app.library.look.value.rests && SystemClock.elapsedRealtime() - touchedAt > limit) {
                    rest()
                    Log.i("OlcStream", "Boşta ekran koruyucusu açıldı")
                }
            }
        } finally { idle?.dismiss() }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (isFinishing) app.playback.stop()
    }
}
