package com.olcayaksoy01.olcstream.player

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.app.PendingIntent
import androidx.annotation.OptIn
import androidx.core.net.toUri
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.session.MediaController
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.MoreExecutors
import com.olcayaksoy01.olcstream.MainActivity
import com.olcayaksoy01.olcstream.core.Http
import com.olcayaksoy01.olcstream.core.RadioStation
import java.util.concurrent.ExecutionException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

/** Radyo uygulama kapalıyken de çalar, bildirimden ve kilit ekranından denetlenir. */
class RadioService : MediaSessionService() {
    private var session: MediaSession? = null

    @OptIn(UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        val player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(OkHttpDataSource.Factory(Http.client).setUserAgent(Http.USER_AGENT)))
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session = MediaSession.Builder(this, player).setSessionActivity(open).setCallback(Addresses).build()
    }

    /** Adres oynatıcıya ulaşana kadar yalnızca istek bilgisinde taşınır. */
    private object Addresses : MediaSession.Callback {
        override fun onAddMediaItems(session: MediaSession, controller: MediaSession.ControllerInfo, items: MutableList<MediaItem>) =
            Futures.immediateFuture(items.map { item -> item.requestMetadata.mediaUri?.let { item.buildUpon().setUri(it).build() } ?: item }.toMutableList())
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

    override fun onDestroy() {
        session?.run { player.release(); release() }
        session = null
        super.onDestroy()
    }
}

data class RadioState(val station: RadioStation? = null, val isPlaying: Boolean = false, val isLoading: Boolean = false, val song: String? = null, val hasFailed: Boolean = false)

/** Ekranların radyoyla konuştuğu yer. */
class Radio(private val context: Context) : Player.Listener {
    private val mutableState = MutableStateFlow(RadioState())
    val state: StateFlow<RadioState> = mutableState
    private var controller: MediaController? = null
    private var isConnecting = false
    var onStart: () -> Unit = {}

    private val preferences = context.getSharedPreferences("radyo", Context.MODE_PRIVATE)
    /** En son seçilen radyo. */
    val last: RadioStation? get() = preferences.getString("son", null)?.let { try { Json.decodeFromString(RadioStation.serializer(), it) } catch (_: SerializationException) { null } }
    /** Sekmeye gelince kendiliğinden başladı, sekmeden çıkınca susar. */
    var isAutomatic = false
        private set

    fun play(station: RadioStation, isAutomatic: Boolean = false) {
        this.isAutomatic = isAutomatic
        if (!isAutomatic) preferences.edit().putString("son", Json.encodeToString(RadioStation.serializer(), station)).apply()
        onStart()
        mutableState.value = RadioState(station, isLoading = true)
        withController { controller ->
            val metadata = MediaMetadata.Builder().setTitle(station.name).setArtist("Olc Stream").setStation(station.name)
                .setMediaType(MediaMetadata.MEDIA_TYPE_RADIO_STATION).setArtworkUri(station.logo?.toUri()).build()
            val item = MediaItem.Builder().setMediaId(station.id).setMediaMetadata(metadata)
                .setRequestMetadata(MediaItem.RequestMetadata.Builder().setMediaUri(station.url.toUri()).build())
            controller.setMediaItem(item.build())
            controller.prepare()
            controller.play()
        }
    }

    fun toggle() = withController { controller ->
        if (controller.isPlaying) controller.pause() else {
            onStart()
            // Canlı yayın durduğu yerden değil, şimdiki andan sürer.
            controller.seekToDefaultPosition()
            controller.prepare()
            controller.play()
        }
    }

    fun pause() { controller?.pause() }

    fun stop() {
        controller?.run { stop(); clearMediaItems() }
        mutableState.value = RadioState()
    }

    private fun withController(action: (MediaController) -> Unit) {
        controller?.takeIf { it.isConnected }?.let { action(it); return }
        if (isConnecting) return
        isConnecting = true
        val future = MediaController.Builder(context, SessionToken(context, ComponentName(context, RadioService::class.java))).buildAsync()
        future.addListener({
            isConnecting = false
            try {
                controller = future.get().also { it.addListener(this) }
                action(controller!!)
            } catch (_: ExecutionException) {
                mutableState.update { it.copy(isLoading = false, hasFailed = true) }
            }
        }, MoreExecutors.directExecutor())
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) = mutableState.update { it.copy(isPlaying = isPlaying) }

    override fun onPlaybackStateChanged(state: Int) = mutableState.update {
        it.copy(isLoading = state == Player.STATE_BUFFERING, hasFailed = if (state == Player.STATE_READY) false else it.hasFailed)
    }

    override fun onPlayerError(error: PlaybackException) = mutableState.update { it.copy(isLoading = false, isPlaying = false, hasFailed = true) }

    override fun onMediaMetadataChanged(metadata: MediaMetadata) = mutableState.update { state ->
        state.copy(song = metadata.title?.toString()?.trim()?.takeIf { it.isNotEmpty() && it != state.station?.name })
    }
}
