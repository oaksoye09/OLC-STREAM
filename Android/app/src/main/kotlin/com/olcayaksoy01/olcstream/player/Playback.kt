package com.olcayaksoy01.olcstream.player

import android.content.Context
import android.media.AudioManager
import android.widget.FrameLayout
import com.olcayaksoy01.olcstream.core.Details
import com.olcayaksoy01.olcstream.core.Episode
import com.olcayaksoy01.olcstream.core.MediaItem
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.MediaServer
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.SkipSpan
import com.olcayaksoy01.olcstream.data.Library
import com.olcayaksoy01.olcstream.data.Progress
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

private const val FREE = "ucretsiz"

enum class Status { Idle, Loading, Playing, Paused, Failed }

data class PlayState(
    val item: MediaItem? = null,
    val subtitle: String? = null,
    val episode: Episode? = null,
    val status: Status = Status.Idle,
    /** Bir kez görüntü geldikten sonraki beklemeler: ekran kararmaz, yalnızca halka döner. */
    val hasStarted: Boolean = false,
    val sources: List<Source> = emptyList(),
    val source: Int = 0,
    val engine: String = "",
    val resolution: String = "",
    val fit: PictureFit = PictureFit.Fit,
    /** Ses ve altyazı listesi değişince artar. */
    val tracks: Int = 0,
    val message: String? = null,
    /** Jenerik, özet ve bitiş yazıları. */
    val skips: List<SkipSpan> = emptyList(),
) {
    val isLive get() = item?.kind == MediaKind.Live
    /** Hesaptan gelmeyen açık yayın: ücretsiz kanal veya kamera. Canlı da olsa doğrudan tam ekran açılır. */
    val isFree get() = item?.account == FREE
    val isOn get() = status != Status.Idle
}

/** Ekrandaki tek görüntülü yayın. Açılmayan yayında öteki adresi, oynatıcıyı ve hesabı sırayla dener. */
class Playback(private val context: Context, private val library: Library) {
    private val scope = library.scope
    private val mutableState = MutableStateFlow(PlayState())
    val state: StateFlow<PlayState> = mutableState
    private val mutableTime = MutableStateFlow(0L to 0L)
    /** Konum ve süre, milisaniye. */
    val time: StateFlow<Pair<Long, Long>> = mutableTime

    /** Görüntülü yayın başlarken radyo susar. */
    var onStart: () -> Unit = {}
    /** Oynarken on saniyede bir. */
    var onWatch: (PlayState, Long, Long) -> Unit = { _, _, _ -> }
    var onStop: () -> Unit = {}

    private var exo: ExoEngine? = null
    private var vlc: VlcEngine? = null
    private var engine: Engine? = null
    private var container: FrameLayout? = null
    private var plan: Plan? = null
    private var opening: Job? = null
    private var ticking: Job? = null
    private var startAt = 0L
    private var details: Details? = null
    private var waitingSince = 0L
    private var playingSince = 0L
    private var restarts = 0
    private var hasWaited = false
    private val needsVlc = HashSet<String>()
    private var resumesLive = false
    /** Sunucunun yayını neden vermediği. */
    private var problem: String? = null

    // region Açma

    fun playChannel(channel: MediaItem) {
        if (state.value.item?.id == channel.id && state.value.status != Status.Failed && state.value.isOn) return
        val sources = library.catalog(MediaKind.Live).value.variants(channel).let { list ->
            // Listede görünen en iyi karşılıktır, kalanlar hesap sırasıyla denenir.
            list.map { source(it) }.filter { it.urls.isNotEmpty() }
        }
        library.watched(channel)
        start(PlayState(item = channel, sources = sources), 0)
    }

    fun playFree(title: String, address: String, isLive: Boolean = true) {
        val item = MediaItem("$FREE/$address", FREE, if (isLive) MediaKind.Live else MediaKind.Movie, title, direct = address)
        start(PlayState(item = item, sources = listOf(Source(item.id, "", listOf(address)))), 0)
    }

    fun playMovie(movie: MediaItem, startAt: Long = 0) {
        val sources = library.catalog(MediaKind.Movie).value.variants(movie).map { source(it) }.filter { it.urls.isNotEmpty() }
        start(PlayState(item = movie, sources = sources), startAt)
    }

    fun playEpisode(series: MediaItem, details: Details, episode: Episode, startAt: Long = 0) {
        val account = library.account(series.account) ?: return
        start(
            PlayState(
                item = series, subtitle = "${episode.season}. sezon ${episode.number}. bölüm", episode = episode,
                sources = listOf(Source("${series.id}/${episode.id}", account.name, if (account.type != null) Plan.pending(account) else listOf(account.episode(episode.id, episode.extension))))),
            startAt)
        this.details = details
    }

    private fun source(item: MediaItem): Source {
        val account = library.account(item.account)
        return Source(item.id, listOfNotNull(account?.name, item.quality?.label).joinToString(" · "), Plan.urls(item, account))
    }

    private fun start(new: PlayState, startAt: Long) {
        saveProgress()
        onStart()
        details = null
        this.startAt = startAt
        restarts = 0
        hasWaited = false
        problem = null
        plan = Plan(new.sources, library.settings.value.player) { it in needsVlc }
        mutableTime.value = startAt to 0L
        mutableState.value = new.copy(status = Status.Loading, fit = state.value.fit)
        open()
        tick()
        val item = new.item?.takeIf { it.kind != MediaKind.Live } ?: return
        scope.launch {
            val skips = library.server(item.account)?.skips(item, new.episode).orEmpty()
            mutableState.update { if (it.item?.id == item.id && it.episode == new.episode) it.copy(skips = skips) else it }
        }
    }

    private fun open() {
        val attempt = plan?.current
        if (attempt == null) {
            fail()
            return
        }
        waitingSince = now()
        playingSince = 0
        mutableState.update { it.copy(status = Status.Loading, source = plan?.source ?: 0, resolution = "", message = null) }
        opening?.cancel()
        opening = scope.launch {
            // Önceki bağlantı kapanmadan yenisi açılırsa tek bağlantılık hesap yayını vermez.
            engine?.close()
            val next = if (attempt.usesVlc) vlc ?: VlcEngine(context, listener(true)).also { vlc = it } else exo ?: ExoEngine(context, listener(false)).also { exo = it }
            if (next !== engine) {
                engine?.detach()
                engine = next
                container?.let(next::attach)
            }
            next.setFit(state.value.fit)
            if (attempt.usesVlc) requestFocus()
            mutableState.update { it.copy(engine = next.name) }
            waitingSince = now()
            val url = try { address(attempt.url) } catch (error: SourceException) { problem = error.message; null }
            if (url == null) { scope.launch { tryNext(Failure.Unreachable) }; return@launch }
            waitingSince = now()
            next.open(url, startAt, state.value.isLive)
        }
    }

    /** Stalker, Jellyfin, Plex ve eklentiler adresi ancak açılırken verir. */
    private suspend fun address(url: String): String? {
        if (!url.startsWith(MediaServer.PENDING)) return url
        val source = state.value.sources.getOrNull(plan?.source ?: 0) ?: return null
        val now = state.value
        val item = (if (now.episode != null) now.item else library.catalog(now.item?.kind ?: return null).value.item(source.id) ?: now.item) ?: return null
        return library.server(item.account)?.streams(item, now.episode)?.getOrNull(url.removePrefix(MediaServer.PENDING).toInt())
    }

    private fun fail() {
        scope.launch { engine?.close() }
        ticking?.cancel()
        mutableState.update {
            it.copy(
                status = Status.Failed,
                message = if (it.sources.isEmpty()) "Bu içeriğin hesabı artık ekli değil." else if (problem != null) problem else if (it.isLive) "Bu kanal şu an açılmıyor." else "Bu video açılmadı.")
        }
    }

    private fun tryNext(failure: Failure) {
        val attempt = plan?.current ?: return
        if (failure == Failure.Format && !attempt.usesVlc) state.value.sources.getOrNull(state.value.source)?.let { needsVlc += it.id }
        // Film ortasında kesilirse kaldığı yerden sürer.
        if (!state.value.isLive) startAt = maxOf(startAt, mutableTime.value.first)
        if (plan?.advance(failure) == true) open() else if (hasWaited) fail() else waitAndOpen()
    }

    /** Sunucu bir önceki kanalın bağlantısını hemen kapatmayabilir ve yenisini reddeder. Hepsi bir kez daha denenir. */
    private fun waitAndOpen() {
        hasWaited = true
        waitingSince = 0
        mutableState.update { it.copy(status = Status.Loading) }
        opening?.cancel()
        opening = scope.launch {
            engine?.close()
            delay(2_000)
            plan = Plan(state.value.sources, library.settings.value.player) { it in needsVlc }
            open()
        }
    }

    fun retry() {
        val now = state.value
        hasWaited = false
        plan = Plan(now.sources, library.settings.value.player) { it in needsVlc }
        open()
        tick()
    }

    /** Kullanıcının seçtiği hesap başa alınır, açılmazsa ötekiler yine denenir. */
    fun chooseSource(index: Int) {
        val now = state.value
        val chosen = now.sources.getOrNull(index) ?: return
        if (!now.isLive) startAt = mutableTime.value.first
        mutableState.update { it.copy(sources = listOf(chosen) + now.sources.filter { source -> source.id != chosen.id }, hasStarted = false) }
        retry()
    }

    private fun listener(isVlc: Boolean) = object : Engine.Listener {
        private val isCurrent get() = opening?.isActive != true && engine === (if (isVlc) vlc else exo) && state.value.isOn && state.value.status != Status.Failed

        override fun onReady() {
            if (!isCurrent) return
            waitingSince = 0
            if (playingSince == 0L) playingSince = now()
            mutableState.update { if (it.status == Status.Loading) it.copy(status = Status.Playing, hasStarted = true, resolution = engine?.resolution.orEmpty()) else it }
        }

        override fun onBuffering() {
            if (!isCurrent || state.value.status == Status.Paused) return
            if (waitingSince == 0L) waitingSince = now()
            mutableState.update { it.copy(status = Status.Loading) }
        }

        override fun onEnded() {
            if (!isCurrent) return
            if (state.value.isLive) restart() else finished()
        }

        override fun onFailed(failure: Failure) {
            if (!isCurrent) return
            // Uzun süre oynadıktan sonra kesilen yayın önce aynı yerden yeniden açılır.
            if (playingSince > 0 && now() - playingSince > 20_000 && failure != Failure.Format) restart() else tryNext(failure)
        }

        override fun onTracksChanged() {
            if (isCurrent) mutableState.update { it.copy(tracks = it.tracks + 1, resolution = engine?.resolution.orEmpty()) }
        }

        override fun onPlayingChanged(isPlaying: Boolean) {
            if (!isCurrent) return
            mutableState.update {
                when {
                    isPlaying && it.status == Status.Paused -> it.copy(status = Status.Playing)
                    !isPlaying && it.status == Status.Playing && waitingSince == 0L -> it.copy(status = Status.Paused)
                    else -> it
                }
            }
        }
    }

    /** Kesilen yayını aynı yerden açar. Üst üste kesiliyorsa sıradaki denenir. */
    private fun restart() {
        if (playingSince > 0 && now() - playingSince > 60_000) restarts = 0
        if (++restarts > 2) { restarts = 0; tryNext(Failure.Unreachable) } else {
            if (!state.value.isLive) startAt = mutableTime.value.first
            open()
        }
    }

    private fun finished() {
        val now = state.value
        val item = now.item ?: return
        saveProgress(ended = true)
        val next = now.episode?.let(::episodeAfter)
        val details = details
        if (next != null && details != null && library.settings.value.playsNext) playEpisode(item, details, next) else stop()
    }

    private fun episodeAfter(episode: Episode): Episode? {
        val all = details?.seasons.orEmpty().flatMap { it.episodes }
        return all.getOrNull(all.indexOfFirst { it.id == episode.id } + 1)?.takeIf { all.any { it.id == episode.id } }
    }

    val nextEpisode: Episode? get() = state.value.episode?.let(::episodeAfter)

    fun playNextEpisode() {
        val (item, details, next) = Triple(state.value.item ?: return, details ?: return, nextEpisode ?: return)
        playEpisode(item, details, next)
    }

    // endregion
    // region Denetim

    fun togglePause() {
        when (state.value.status) {
            Status.Paused -> {
                mutableState.update { it.copy(status = Status.Playing) }
                // Duraklatılan canlı yayın sunucuda akıp gider, yeniden açılır.
                if (state.value.isLive) open() else engine?.play()
            }
            Status.Failed -> retry()
            Status.Idle -> Unit
            else -> {
                engine?.pause()
                waitingSince = 0
                mutableState.update { it.copy(status = Status.Paused) }
            }
        }
    }

    fun seek(position: Long) {
        val target = position.coerceIn(0, mutableTime.value.second.takeIf { it > 0 } ?: Long.MAX_VALUE)
        engine?.seek(target)
        mutableTime.value = target to mutableTime.value.second
    }

    fun skip(milliseconds: Long) = seek(mutableTime.value.first + milliseconds)

    fun stop() {
        saveProgress()
        onStop()
        ticking?.cancel()
        opening?.cancel()
        val closing = engine
        mutableState.update { PlayState(fit = it.fit) }
        scope.launch { closing?.close() }
    }

    fun setFit(fit: PictureFit) {
        mutableState.update { it.copy(fit = fit) }
        engine?.setFit(fit)
    }

    val audioTracks get() = engine?.audioTracks.orEmpty()
    val textTracks get() = engine?.textTracks.orEmpty()
    fun selectAudio(id: String) { engine?.selectAudio(id); mutableState.update { it.copy(tracks = it.tracks + 1) } }
    fun selectText(id: String?) { engine?.selectText(id); mutableState.update { it.copy(tracks = it.tracks + 1) } }

    fun attach(container: FrameLayout) {
        if (this.container === container) return
        engine?.detach()
        this.container = container
        engine?.attach(container)
    }

    /** Yeni görünüm eskisi kapanmadan gelebilir, yalnızca hâlâ kendisiyse bırakılır. */
    fun detach(container: FrameLayout) {
        if (this.container !== container) return
        engine?.detach()
        this.container = null
    }

    /** Uygulamadan çıkılınca canlı yayın kapanır, film duraklar. */
    fun enterBackground() {
        val now = state.value
        saveProgress()
        if (now.isLive && now.status != Status.Failed && now.status != Status.Paused) {
            resumesLive = true
            opening?.cancel()
            ticking?.cancel()
            waitingSince = 0
            scope.launch { engine?.close() }
        } else if (now.status == Status.Playing || now.status == Status.Loading) {
            engine?.pause()
            waitingSince = 0
            mutableState.update { it.copy(status = Status.Paused) }
        }
    }

    fun enterForeground() {
        if (!resumesLive) return
        resumesLive = false
        if (state.value.isOn) retry()
    }

    // endregion

    private fun tick() {
        ticking?.cancel()
        ticking = scope.launch {
            var ticks = 0
            while (true) {
                delay(500)
                val engine = engine ?: continue
                if (opening?.isActive == true) continue
                if (!state.value.isLive && state.value.hasStarted && engine.duration > 0) mutableTime.value = engine.position to engine.duration
                if (state.value.status == Status.Playing && state.value.resolution.isEmpty()) engine.resolution.let { size ->
                    if (size.isNotEmpty()) mutableState.update { it.copy(resolution = size) }
                }
                if (++ticks % 20 == 0) saveProgress()
                if (ticks % 20 == 0 && state.value.status == Status.Playing) onWatch(state.value, mutableTime.value.first, mutableTime.value.second)
                val limit = if (state.value.isLive) 12_000 else 30_000
                if (waitingSince > 0 && now() - waitingSince > limit) {
                    waitingSince = now()
                    if (state.value.hasStarted && restarts == 0) restart() else tryNext(Failure.Refused)
                }
            }
        }
    }

    private fun saveProgress(ended: Boolean = false) {
        val now = state.value
        val item = now.item ?: return
        val (position, duration) = mutableTime.value
        if (now.isLive || now.isFree || duration <= 0 || (position < 10_000 && !ended)) return
        library.watched(
            Progress(
                item = item, position = if (ended) duration else position, duration = duration, watchedAt = System.currentTimeMillis(),
                season = now.episode?.season, episode = now.episode?.number, episodeId = now.episode?.id))
    }

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        // Telefon çalınca ya da başka uygulama ses açınca durur. ExoPlayer bunu kendisi yapar.
        if (change < 0 && change != AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK && engine === vlc && state.value.status == Status.Playing) togglePause()
    }

    @Suppress("DEPRECATION")
    private fun requestFocus() {
        (context.getSystemService(Context.AUDIO_SERVICE) as AudioManager)
            .requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
    }

    private fun now() = android.os.SystemClock.elapsedRealtime()
}
