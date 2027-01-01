package com.olcayaksoy01.olcstream.player

import android.content.Context
import android.net.Uri
import android.view.ViewGroup
import android.widget.FrameLayout
import java.util.concurrent.Executors
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext
import org.videolan.libvlc.LibVLC
import org.videolan.libvlc.Media
import org.videolan.libvlc.MediaPlayer
import org.videolan.libvlc.util.VLCVideoLayout

/** Telefonun açamadığı biçimleri (MPEG-2, AC-3, AVI…) kendi çözücüleriyle açan yedek oynatıcı. */
class VlcEngine(private val context: Context, private val listener: Engine.Listener) : Engine {
    private val vlc = LibVLC(context, arrayListOf("--no-video-title-show", "--audio-time-stretch", "--http-reconnect", "--quiet"))
    private val player = MediaPlayer(vlc)
    private var layout: VLCVideoLayout? = null
    private var fit = PictureFit.Fit
    private var isOpen = false
    private var size = ""
    private var startAt = 0L

    // Durdurma ağ bağlantısının kapanmasını bekler, ana iş parçacığında yapılırsa ekran donar.
    private val closing = Executors.newSingleThreadExecutor().asCoroutineDispatcher()

    init {
        player.setEventListener { event ->
            if (!isOpen) return@setEventListener
            when (event.type) {
                MediaPlayer.Event.Playing -> {
                    if (startAt > 0) { player.time = startAt; startAt = 0 }
                    listener.onPlayingChanged(true)
                }
                MediaPlayer.Event.Paused -> listener.onPlayingChanged(false)
                MediaPlayer.Event.Buffering -> if (event.buffering >= 100f) listener.onReady() else listener.onBuffering()
                MediaPlayer.Event.Vout -> {
                    resize()
                    listener.onReady()
                    listener.onTracksChanged()
                }
                MediaPlayer.Event.ESAdded, MediaPlayer.Event.ESDeleted -> listener.onTracksChanged()
                MediaPlayer.Event.EndReached -> listener.onEnded()
                // VLC nedenini söylemez.
                MediaPlayer.Event.EncounteredError -> listener.onFailed(Failure.Unreachable)
            }
        }
    }

    override val name = "VLC"
    override val position get() = if (startAt > 0) startAt else if (isOpen) player.time.coerceAtLeast(0) else 0
    override val duration get() = if (isOpen) player.length.coerceAtLeast(0) else 0
    /** VLC boyutu görüntü başladıktan bir süre sonra öğrenir, o yüzden her soruşta bakılır. */
    override val resolution: String get() {
        if (isOpen && size.isEmpty()) player.currentVideoTrack?.takeIf { it.width > 0 }?.let { size = "${it.width}x${it.height}" }
        return size
    }

    override fun open(url: String, startAt: Long, isLive: Boolean) {
        size = ""
        this.startAt = startAt
        isOpen = true
        val media = Media(vlc, Uri.parse(url))
        media.setHWDecoderEnabled(true, false)
        media.addOption(":network-caching=${if (isLive) 1500 else 3000}")
        player.media = media
        media.release()
        player.play()
    }

    override fun play() = player.play()
    override fun pause() = player.pause()
    override fun seek(position: Long) { player.time = position }

    override suspend fun close() {
        if (!isOpen) return
        isOpen = false
        withContext(closing) { player.stop() }
    }

    override fun attach(container: FrameLayout) {
        detach()
        // VLC görüntünün boyunu ancak görünüm etkinliğin içindeyse ayarlar, uygulamanın bağlamıyla köşede küçük kalır.
        layout = VLCVideoLayout(container.context).also {
            container.addView(it, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            player.attachViews(it, null, true, false)
            it.addOnLayoutChangeListener { _, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
                if (right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop) resize()
            }
        }
        setFit(fit)
    }

    /** Telefon dönerken açılan görüntünün boyu, yer belli olunca yeniden ayarlanır. */
    private fun resize() {
        val layout = layout ?: return
        for (wait in longArrayOf(0, 400)) layout.postDelayed({ if (this.layout === layout) player.updateVideoSurfaces() }, wait)
    }

    override fun detach() {
        val layout = layout ?: return
        player.detachViews()
        (layout.parent as? ViewGroup)?.removeView(layout)
        this.layout = null
    }

    override fun setFit(fit: PictureFit) {
        this.fit = fit
        player.videoScale = when (fit) {
            PictureFit.Fit -> MediaPlayer.ScaleType.SURFACE_BEST_FIT
            PictureFit.Crop -> MediaPlayer.ScaleType.SURFACE_FIT_SCREEN
            PictureFit.Stretch -> MediaPlayer.ScaleType.SURFACE_FILL
            PictureFit.Wide -> MediaPlayer.ScaleType.SURFACE_16_9
            PictureFit.Square -> MediaPlayer.ScaleType.SURFACE_4_3
        }
    }

    private fun tracks(list: Array<MediaPlayer.TrackDescription>?, selected: Int) =
        list.orEmpty().filter { it.id >= 0 }.map { Track("${it.id}", it.name.orEmpty(), it.id == selected) }

    override val audioTracks get() = if (isOpen) tracks(player.audioTracks, player.audioTrack) else emptyList()
    override val textTracks get() = if (isOpen) tracks(player.spuTracks, player.spuTrack) else emptyList()
    override fun selectAudio(id: String) { player.audioTrack = id.toInt() }
    override fun selectText(id: String?) { player.spuTrack = id?.toInt() ?: -1 }
}
