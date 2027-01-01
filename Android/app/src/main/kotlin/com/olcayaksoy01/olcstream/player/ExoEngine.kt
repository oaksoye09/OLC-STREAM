package com.olcayaksoy01.olcstream.player

import android.content.Context
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ts.DefaultTsPayloadReaderFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.olcayaksoy01.olcstream.core.Http
import java.util.Locale
import java.util.concurrent.TimeUnit

/** Android'in kendi çözücülerini kullanan oynatıcı. Hızlı açılır ve az pil harcar. */
@OptIn(UnstableApi::class)
class ExoEngine(private val context: Context, private val listener: Engine.Listener) : Engine, Player.Listener {
    private val player: ExoPlayer = ExoPlayer.Builder(context)
        .setRenderersFactory(DefaultRenderersFactory(context).setEnableDecoderFallback(true))
        .setMediaSourceFactory(
            DefaultMediaSourceFactory(
                OkHttpDataSource.Factory(Http.client.newBuilder().connectTimeout(8, TimeUnit.SECONDS).readTimeout(15, TimeUnit.SECONDS).build())
                    .setUserAgent(Http.USER_AGENT),
                // Yayınların çoğunda anahtar kare seyrektir, ilk görüntü beklenmeden gelsin.
                DefaultExtractorsFactory().setTsExtractorFlags(DefaultTsPayloadReaderFactory.FLAG_ALLOW_NON_IDR_KEYFRAMES).setConstantBitrateSeekingEnabled(true)))
        .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(15_000, 50_000, 1_000, 2_500).build())
        .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
        .setHandleAudioBecomingNoisy(true)
        .setSeekBackIncrementMs(10_000)
        .build()
    private var view: PlayerView? = null
    private var fit = PictureFit.Fit

    init { player.addListener(this) }

    override val name = "ExoPlayer"
    override val position get() = player.currentPosition
    override val duration get() = player.duration.takeIf { it != C.TIME_UNSET && !player.isCurrentMediaItemLive } ?: 0
    override val resolution get() = player.videoSize.let { if (it.width > 0) "${it.width}x${it.height}" else "" }

    override fun open(url: String, startAt: Long, isLive: Boolean) {
        val item = MediaItem.Builder().setUri(url)
        if (".m3u8" in url) item.setMimeType(MimeTypes.APPLICATION_M3U8)
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .clearOverrides().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false).setPreferredAudioLanguages("tr", "tur").setPreferredTextLanguages("tr", "tur").build()
        if (isLive || startAt <= 0) player.setMediaItem(item.build()) else player.setMediaItem(item.build(), startAt)
        player.prepare()
        player.playWhenReady = true
    }

    override fun play() = player.play()
    override fun pause() = player.pause()
    override fun seek(position: Long) = player.seekTo(position)

    override suspend fun close() {
        player.stop()
        player.clearMediaItems()
    }

    override fun attach(container: FrameLayout) {
        detach()
        view = PlayerView(context).apply {
            useController = false
            setShutterBackgroundColor(android.graphics.Color.BLACK)
            player = this@ExoEngine.player
        }.also { container.addView(it, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT) }
        setFit(fit)
    }

    override fun detach() {
        val view = view ?: return
        view.player = null
        (view.parent as? ViewGroup)?.removeView(view)
        this.view = null
    }

    override fun setFit(fit: PictureFit) {
        this.fit = fit
        val view = view ?: return
        view.resizeMode = when (fit) {
            PictureFit.Crop -> AspectRatioFrameLayout.RESIZE_MODE_ZOOM
            PictureFit.Stretch -> AspectRatioFrameLayout.RESIZE_MODE_FILL
            else -> AspectRatioFrameLayout.RESIZE_MODE_FIT
        }
        val frame = view.findViewById<AspectRatioFrameLayout>(androidx.media3.ui.R.id.exo_content_frame)
        when (fit) {
            PictureFit.Wide -> frame.setAspectRatio(16f / 9)
            PictureFit.Square -> frame.setAspectRatio(4f / 3)
            else -> player.videoSize.let { if (it.height > 0) frame.setAspectRatio(it.width * it.pixelWidthHeightRatio / it.height) }
        }
    }

    override fun onVideoSizeChanged(size: androidx.media3.common.VideoSize) {
        // Görünüm oranı yayından alır, seçilen sabit oran yeniden uygulanır.
        view?.post { setFit(fit) }
        listener.onTracksChanged()
    }

    override fun onPlaybackStateChanged(state: Int) {
        when (state) {
            Player.STATE_READY -> listener.onReady()
            Player.STATE_BUFFERING -> listener.onBuffering()
            Player.STATE_ENDED -> listener.onEnded()
            else -> Unit
        }
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) = listener.onPlayingChanged(isPlaying)

    override fun onPlayerError(error: PlaybackException) {
        if (error.errorCode == PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW) {
            player.seekToDefaultPosition()
            player.prepare()
            return
        }
        listener.onFailed(
            when (error.errorCode) {
                PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED, PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
                PlaybackException.ERROR_CODE_TIMEOUT -> Failure.Unreachable
                in 2000..2999 -> Failure.Refused
                else -> Failure.Format
            })
    }

    override fun onTracksChanged(tracks: Tracks) {
        // Telefonun çözemediği görüntü veya ses hata vermeden atlanır: ses gelir görüntü gelmez ya da tersi.
        val isUnplayable = listOf(C.TRACK_TYPE_VIDEO, C.TRACK_TYPE_AUDIO).any { tracks.containsType(it) && !tracks.isTypeSupported(it) }
        if (isUnplayable) listener.onFailed(Failure.Format) else listener.onTracksChanged()
    }

    private fun tracks(type: Int) = player.currentTracks.groups.withIndex().filter { it.value.type == type }.flatMap { (index, group) ->
        (0 until group.length).filter { group.isTrackSupported(it) }.map { track ->
            val format = group.getTrackFormat(track)
            Track("$index:$track", languageName(format.language) ?: format.label ?: "", group.isTrackSelected(track))
        }
    }.mapIndexed { index, track -> if (track.label.isEmpty()) track.copy(label = "${index + 1}. seçenek") else track }

    override val audioTracks get() = tracks(C.TRACK_TYPE_AUDIO)
    override val textTracks get() = tracks(C.TRACK_TYPE_TEXT)

    private fun select(id: String, type: Int) {
        val (group, track) = id.split(':').map(String::toInt)
        val target = player.currentTracks.groups.getOrNull(group) ?: return
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon().setTrackTypeDisabled(type, false)
            .setOverrideForType(TrackSelectionOverride(target.mediaTrackGroup, track)).build()
    }

    override fun selectAudio(id: String) = select(id, C.TRACK_TYPE_AUDIO)

    override fun selectText(id: String?) {
        if (id != null) return select(id, C.TRACK_TYPE_TEXT)
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
    }
}

private val turkish: Locale = Locale.forLanguageTag("tr")

/** "tur" → "Türkçe". */
internal fun languageName(code: String?): String? {
    if (code.isNullOrBlank() || code == "und") return null
    return Locale.forLanguageTag(code).getDisplayLanguage(turkish).takeIf { it.isNotEmpty() && it != code }?.replaceFirstChar { it.titlecase(turkish) } ?: code
}
