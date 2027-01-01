package com.olcayaksoy01.olcstream.ui
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.net.toUri
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.AccountRecord
import com.olcayaksoy01.olcstream.core.CardSection
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.SecureDns
import com.olcayaksoy01.olcstream.data.Decoder
import com.olcayaksoy01.olcstream.data.Enhance
import com.olcayaksoy01.olcstream.data.LiveOpening
import com.olcayaksoy01.olcstream.data.PictureColor
import com.olcayaksoy01.olcstream.data.PlayOptions
import com.olcayaksoy01.olcstream.data.PlayerChoice
import com.olcayaksoy01.olcstream.data.Progress
import com.olcayaksoy01.olcstream.data.Stability
import com.olcayaksoy01.olcstream.data.Strength
import com.olcayaksoy01.olcstream.data.SubtitleStyle
import com.olcayaksoy01.olcstream.data.TextEdge
import com.olcayaksoy01.olcstream.data.TextFamily
import com.olcayaksoy01.olcstream.data.TextGround
import com.olcayaksoy01.olcstream.data.TextPlace
import com.olcayaksoy01.olcstream.data.TextSize
import com.olcayaksoy01.olcstream.data.TextTint
import com.olcayaksoy01.olcstream.data.TextWeight
import com.olcayaksoy01.olcstream.isSmall
import com.olcayaksoy01.olcstream.player.MpvEngine
import com.olcayaksoy01.olcstream.player.Outside
import com.olcayaksoy01.olcstream.player.PictureFit
import com.olcayaksoy01.olcstream.player.PlayState
import com.olcayaksoy01.olcstream.player.Playback
import com.olcayaksoy01.olcstream.player.languageName
import com.olcayaksoy01.olcstream.player.typeface
import java.io.IOException
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** Yana kayan seçenekler. Kumandayla da gezilir. */
@Composable
fun <T> Choices(title: String, all: List<T>, selected: T, name: (T) -> String, pick: (T) -> Unit) = Column {
    Text(title, Modifier.padding(start = 4.dp, top = 8.dp), fontSize = 16.sp, fontWeight = FontWeight.Medium)
    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { items(all) { FilterChip(it == selected, { pick(it) }, { Text(name(it), maxLines = 1) }, Modifier.tvFocus(ChipShape)) } }
}

/** Eksi ve artıyla değişen sayı. */
@Composable
fun StepRow(title: String, text: String, value: Int, range: IntRange, step: Int = 1, pick: (Int) -> Unit) = Row(Modifier.fillMaxWidth().padding(start = 4.dp, top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
    Text(title, Modifier.weight(1f), fontSize = 16.sp)
    FilterChip(false, { pick((value - step).coerceIn(range)) }, { Text("−", fontSize = 18.sp) }, Modifier.tvFocus(ChipShape))
    Text(text, Modifier.padding(horizontal = 10.dp), fontSize = 16.sp, fontWeight = FontWeight.Medium)
    FilterChip(false, { pick((value + step).coerceIn(range)) }, { Text("+", fontSize = 18.sp) }, Modifier.tvFocus(ChipShape))
}

/** TalkBack gibi bir ekran okuyucu açık. */
val android.content.Context.isSpoken get() = (getSystemService(android.content.Context.ACCESSIBILITY_SERVICE) as? android.view.accessibility.AccessibilityManager)?.isTouchExplorationEnabled == true

private enum class OptionPage { Main, Subtitle, Style, Enhance, Cast }

val languages = listOf("" to "Yayının kendi seçimi", "tr" to "Türkçe", "en" to "İngilizce", "de" to "Almanca", "fr" to "Fransızca", "es" to "İspanyolca", "it" to "İtalyanca", "ru" to "Rusça", "ar" to "Arapça")
private val speeds = listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f)
private fun speedName(speed: Float) = if (speed == 1f) "Normal" else "${if (speed % 1 == 0f) speed.toInt().toString() else speed.toString().replace('.', ',')}x"

/** Oynatıcının bütün seçimleri. Sayfalar aynı pencerenin içinde açılır, geri tuşu ana sayfaya döner. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OptionsSheet(app: OlcStreamApp, state: PlayState, onClose: () -> Unit) {
    var page by remember { mutableStateOf(OptionPage.Main) }
    ModalBottomSheet(onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        BackHandler(page != OptionPage.Main) { page = if (page == OptionPage.Style) OptionPage.Subtitle else OptionPage.Main }
        val focus = remember(page) { PageFocus() }
        CompositionLocalProvider(LocalPageFocus provides focus) {
            Column(Modifier.verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (page != OptionPage.Main) FramedCard(onClick = { page = if (page == OptionPage.Style) OptionPage.Subtitle else OptionPage.Main }, first = true) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, null); Text("Geri") }
                when (page) {
                    OptionPage.Main -> MainOptions(app, state, onClose) { page = it }
                    OptionPage.Subtitle -> SubtitleOptions(app, state) { page = OptionPage.Style }
                    OptionPage.Style -> SubtitleStyleOptions(app)
                    OptionPage.Enhance -> EnhanceOptions(app, state.engine)
                    OptionPage.Cast -> CastOptions(app, onClose)
                }
            }
        }
    }
}

@Composable
private fun MainOptions(app: OlcStreamApp, state: PlayState, onClose: () -> Unit, open: (OptionPage) -> Unit) {
    val playback = app.playback
    val captions by playback.captions.state.collectAsStateWithLifecycle()
    val speed by playback.speed.collectAsStateWithLifecycle()
    val sleep by playback.sleep.collectAsStateWithLifecycle()
    val options by app.library.options.collectAsStateWithLifecycle()
    // Listeler ancak yayın açılınca belli olur, sayfa açıkken de yenilenir.
    val (audio, text) = remember(state.tracks, state.status) { playback.audioTracks to playback.textTracks }
    val subtitle = captions.file ?: captions.selected?.let { languageName(it.language) ?: it.language } ?: text.firstOrNull { it.isSelected }?.label ?: "Kapalı"
    CountRow("Altyazı: $subtitle", null, first = true) { open(OptionPage.Subtitle) }
    CountRow("Olc Enhance: " + if (options.enhance.isOn) "Açık" else "Kapalı", null) { open(OptionPage.Enhance) }
    if (!LocalIsTv.current) CountRow("Televizyona gönder", null) { open(OptionPage.Cast) }
    if (state.sources.size > 1) {
        ListTitle("Yayının geldiği hesap")
        state.sources.forEachIndexed { index, source -> Option(source.label.ifEmpty { "Yayın ${index + 1}" }, index == state.source) { playback.chooseSource(index); onClose() } }
    }
    if (audio.size > 1) {
        ListTitle("Ses")
        for (track in audio) Option(track.label, track.isSelected) { playback.selectAudio(track.id) }
    }
    state.address?.let { address ->
        // MX Player, VLC, Just Player ve ötekiler: cihazda yüklü olan her oynatıcı.
        val others = remember { playback.outside.players(address) }
        if (others.isNotEmpty()) ListTitle("Başka oynatıcıda aç")
        for (other in others) CountRow(other.name, null) {
            // Filme kaldığı yerden devam edilir.
            val (position, duration) = playback.time.value
            val watching = state.item?.takeIf { !state.isLive && !state.isFree }?.let { Progress(it, position, duration, System.currentTimeMillis(), state.episode?.season, state.episode?.number, state.episode?.id) }
            playback.stop()
            playback.outside.open(other, address, state.item?.name, watching)
        }
    }
    Choices("Görüntü oranı", PictureFit.entries, state.fit, { it.title }, playback::setFit)
    if (!state.isLive) Choices("Oynatma hızı", speeds, speed, ::speedName, playback::setSpeed)
    Choices("Uyku zamanlayıcısı", listOfNotNull(null, 15, 30, 45, 60, 90, 0.takeIf { !state.isLive }).let { listOf<Int?>(null) + it }, sleep?.let { end -> if (end == Playback.END_OF_ITEM) 0 else ((end - System.currentTimeMillis()) / 60_000).toInt().let { left -> listOf(15, 30, 45, 60, 90).firstOrNull { left < it } } },
        { when (it) { null -> "Kapalı"; 0 -> "Bitince kapat"; else -> "$it dk" } }, playback::sleepIn)
    Text(listOf(state.engine, state.resolution).filter { it.isNotEmpty() }.joinToString("  ·  "), Modifier.padding(8.dp), color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 13.sp)
}

@Composable
private fun SubtitleOptions(app: OlcStreamApp, state: PlayState, openStyle: () -> Unit) {
    val playback = app.playback
    val captions by playback.captions.state.collectAsStateWithLifecycle()
    val own = remember(state.tracks, state.status) { playback.textTracks }
    val context = LocalContext.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val data = try { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } } catch (_: IOException) { null }
        playback.captions.load(uri.lastPathSegment?.substringAfterLast('/')?.substringAfterLast(':') ?: "Kendi altyazım", data ?: ByteArray(0))
    }
    CountRow("Altyazı görünümü", null) { openStyle() }
    if (captions.isOn) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        OutlinedButton({ playback.captions.setDelay(captions.delay - 500) }, Modifier.tvFocus(CircleShape)) { Text("Öne al") }
        Text("%+.1f sn".format(captions.delay / 1000f), Modifier.weight(1f), textAlign = TextAlign.Center)
        OutlinedButton({ playback.captions.setDelay(captions.delay + 500) }, Modifier.tvFocus(CircleShape)) { Text("Geciktir") }
    }
    Option("Kapalı", !captions.isOn && own.none { it.isSelected }) { playback.captions.select(null); playback.selectText(null) }
    for (track in own) Option(track.label, track.isSelected && !captions.isOn) { playback.captions.select(null); playback.selectText(track.id) }
    if (!state.isLive) {
        captions.file?.let { Option(it, true) { } }
        CountRow("Kendi altyazını yükle (SRT, VTT)", null) { try { picker.launch(arrayOf("*/*")) } catch (_: ActivityNotFoundException) { } }
        for ((language, list) in captions.options.groupBy { it.language }) {
            ListTitle(languageName(language) ?: language)
            list.forEachIndexed { index, option -> Option(option.name.ifEmpty { "${index + 1}. altyazı" }, option == captions.selected) { playback.selectText(null); playback.captions.select(option) } }
        }
        if (captions.isLoading) Hint("Altyazı alınıyor")
        captions.message?.let { Hint(it) }
        Hint("İnternetteki altyazılar OpenSubtitles'tan gelir.")
    }
}

@Composable
fun SubtitleStyleOptions(app: OlcStreamApp) {
    val options by app.library.options.collectAsStateWithLifecycle()
    val style = options.subtitle
    fun set(change: SubtitleStyle.() -> SubtitleStyle) = app.library.updateOptions { it.copy(subtitle = it.subtitle.change()) }
    Box(Modifier.fillMaxWidth().height(96.dp).clip(CardShape).background(Color(0xFF3B5B6B)), Alignment.Center) {
        Text("Altyazı böyle görünür", Modifier.background(Color.Black.copy(alpha = style.ground.alpha), CardShape).padding(horizontal = 8.dp, vertical = 2.dp), color = Color(style.color.color), fontSize = (20 * style.factor).sp,
            fontFamily = remember(style) { FontFamily(style.typeface()) }, fontWeight = FontWeight(style.weight.value))
    }
    Choices("Kendiliğinden gelen dil", SubtitleStyle.languages.map { it.first }, style.language, { code -> SubtitleStyle.languages.first { it.first == code }.second }) { set { copy(language = it) } }
    Choices("Renk", TextTint.entries, style.color, { it.title }) { set { copy(color = it) } }
    Choices("Zemin", TextGround.entries, style.ground, { it.title }) { set { copy(ground = it) } }
    StepRow("Yazı boyutu", if (style.sizes == 0) "0 (normal)" else "${style.sizes}", style.sizes, SubtitleStyle.sizeSteps) { set { copy(sizeStep = it) } }
    Choices("Kalınlık", TextWeight.entries, style.weight, { it.title }) { set { copy(weight = it) } }
    Choices("Yazı tipi", TextFamily.entries, style.family, { it.title }) { set { copy(family = it) } }
    Choices("Kenar", TextEdge.entries, style.edge, { it.title }) { set { copy(edge = it) } }
    StepRow("Konum", style.heights.let { if (it == 0) "0 (normal)" else if (it > 0) "$it (yukarı)" else "$it (aşağı)" }, style.heights, SubtitleStyle.heightSteps) { set { copy(heightStep = it) } }
    SwitchRow("Altyazıyı sesli oku", style.readsAloud) { set { copy(readsAloud = it) } }
}

@Composable
fun EnhanceOptions(app: OlcStreamApp, engine: String? = null) {
    val options by app.library.options.collectAsStateWithLifecycle()
    val plan = options.enhance
    fun set(change: Enhance.() -> Enhance) = app.library.updateOptions { it.copy(enhance = it.enhance.change()) }
    if (LocalContext.current.isSmall) Hint("Bu cihazın ekran kartı zayıf, açıkken film takılabilir. Takılırsa kapat.")
    SwitchRow("Olc Enhance", plan.isOn) { set { copy(isOn = it) } }
    if (plan.isOn) {
        Choices("Renk iyileştirme", PictureColor.entries, plan.color, { it.title }) { set { copy(color = it) } }
        if (plan.color != PictureColor.Off) Choices("Renk gücü", Strength.entries, plan.colorStrength, { it.title }) { set { copy(colorStrength = it) } }
        SwitchRow("Keskinlik artırma", plan.sharpens) { set { copy(sharpens = it) } }
        if (plan.sharpens) Choices("Keskinlik gücü", Strength.entries, plan.sharpness, { it.title }) { set { copy(sharpness = it) } }
    }
    Hint(if (!engine.isNullOrEmpty() && engine != "ExoPlayer") "Bu yayın $engine ile açık, Olc Enhance yalnızca ExoPlayer'da çalışır." else "Görüntüyü ekran kartı işler, daha çok pil harcar. Yayın takılırsa kapat.")
}

/** Hangi oynatıcıyla açılacağı. */
@Composable
fun PlayersScreen(app: OlcStreamApp, navigator: Navigator) {
    val options by app.library.options.collectAsStateWithLifecycle()
    val settings by app.library.settings.collectAsStateWithLifecycle()
    fun set(change: PlayOptions.() -> PlayOptions) = app.library.updateOptions { it.change() }
    SettingsPage("Oynatıcı", navigator) {
        for (choice in PlayerChoice.entries) if (choice != PlayerChoice.Mpv || MpvEngine.isAvailable) Option(choice.title, settings.player == choice, first = choice == settings.player) { app.library.update { it.copy(player = choice) } }
        Hint("Otomatik önce cihazın kendi oynatıcısını (ExoPlayer) dener, açamadığı yayını VLC ile açar. mpv en çok biçimi açar ve altyazıyı en iyi o gösterir. Android'in oynatıcısı en az belleği kullanır, kasan televizyonda onu dene.")
        val others = remember { app.playback.outside.players() }
        if (others.isNotEmpty()) {
            Choices("Film ve dizileri şununla aç", listOf(Outside.AUTOMATIC, "") + others.map { it.app }, options.outside.takeIf { chosen -> chosen.isEmpty() || others.any { it.app == chosen } } ?: Outside.AUTOMATIC, { id -> if (id == Outside.AUTOMATIC) "Otomatik" else others.firstOrNull { it.app == id }?.name ?: "Olc Stream" }) { set { copy(outside = it) } }
            Hint("Otomatik önce Olc Stream'de açar, açamadığı filmi yüklü oynatıcıya verir. Canlı kanallar hep burada açılır, onları yayın açıkken Seçenekler'den başka oynatıcıya verebilirsin.")
        }
    }
}

/** Ayarlar'daki oynatma sayfası. */
@Composable
fun PlayerSettingsScreen(app: OlcStreamApp, navigator: Navigator) {
    val options by app.library.options.collectAsStateWithLifecycle()
    val settings by app.library.settings.collectAsStateWithLifecycle()
    fun set(change: PlayOptions.() -> PlayOptions) = app.library.updateOptions { it.change() }
    val isTv = LocalIsTv.current
    SettingsPage("Oynatma ve Canlı TV", navigator) {
        val look by app.library.look.collectAsStateWithLifecycle()
        var showsNews by remember { mutableStateOf(app.extras.showsNews) }
        SwitchRow("Yeni içerik penceresi", showsNews) { showsNews = it; app.extras.showsNews = it }

        ListTitle("Oynatıcı")
        SwitchRow("Oynatıcı düğmeleri alttaki çubukta dursun", options.barButtons) { set { copy(barButtons = it) } }
        SwitchRow("Jeneriği / özeti atla düğmesi", options.showsSkip) { set { copy(showsSkip = it) } }
        SwitchRow("Sonraki bölüm düğmesi", options.showsNext) { set { copy(showsNext = it) } }
        SwitchRow("Önceki bölümlerde", options.showsRecap) { set { copy(showsRecap = it) } }
        SwitchRow("Sessizde otomatik altyazı", options.mutedText) { set { copy(mutedText = it) } }
        SwitchRow("Sonraki bölümü otomatik aç", settings.playsNext) { on -> app.library.update { it.copy(playsNext = on) } }

        ListTitle("Olc Enhance")
        EnhanceOptions(app)

        ListTitle("Pencere ve kilit ekranı")
        if (!isTv) SwitchRow("Kendiliğinden küçük pencere", options.window) { set { copy(window = it) } }
        SwitchRow("Ekran kilitliyken ses sürsün", options.playsLocked) { set { copy(playsLocked = it) } }
        SwitchRow("Radyo öteki sekmelerde de çalsın", look.radioEverywhere) { on -> app.library.updateLook { it.copy(radioEverywhere = on) } }

        ListTitle("Düğmeler")
        Choices("Düğmelerin gizlenme süresi", listOf(2, 3, 4, 6, 10), options.hideAfter, { "$it sn" }) { set { copy(hideAfter = it) } }
        Choices("Atlama süresi", PlayOptions.skips, options.skip, { "$it sn" }) { set { copy(skip = it) } }
        if (!isTv) {
            SwitchRow("Oynatıcıyı yatay başlat", options.landscape) { set { copy(landscape = it) } }
            SwitchRow("Kaydırarak ses ve parlaklık", options.levels) { set { copy(levels = it) } }
        }
        SwitchRow("İzlerken saati göster", look.clock) { on -> app.library.updateLook { it.copy(clock = on) } }
        SwitchRow("İzlerken havayı göster", look.playerWeather) { on -> app.library.updateLook { it.copy(playerWeather = on) } }

        ListTitle("Ses ve altyazı dili")
        Choices("Film ve dizi ses dili", languages, languages.firstOrNull { it.first == options.audio }, { it!!.second }) { set { copy(audio = it!!.first) } }
        Choices("Canlı TV ses dili", listOf("son" to "Son seçtiğim") + languages, (listOf("son" to "Son seçtiğim") + languages).firstOrNull { it.first == options.liveAudio }, { it!!.second }) { set { copy(liveAudio = it!!.first) } }
        Choices("Canlı TV altyazı", listOf("" to "Kapalı") + languages.drop(1), (listOf("" to "Kapalı") + languages.drop(1)).firstOrNull { it.first == options.liveText }, { it!!.second }) { set { copy(liveText = it!!.first) } }

        ListTitle("Bilgi barı")
        SwitchRow("Film bilgi barını göster", options.pauseInfo) { set { copy(pauseInfo = it) } }
        CountRow("Canlı TV bilgi barı: ${options.infoBar.title}", null) { navigator.open(Page.InfoBars) }
        Choices("EPG vurgu rengi", listOf<Tint?>(null) + Tint.entries, Tint.entries.firstOrNull { it.id == options.guideColor }, { it?.title ?: "Menü rengi" }) { set { copy(guideColor = it?.id.orEmpty()) } }

        ListTitle("Canlı TV")
        Choices("Yayın akışı saati", (-12..12).toList(), options.guideShift, { if (it == 0) "Olduğu gibi" else "%+d saat".format(it) }) { set { copy(guideShift = it) } }
        Choices("Canlı TV açılışı", LiveOpening.entries, options.opening, { it.title }) { set { copy(opening = it) } }
        SwitchRow("Kanalı kendiliğinden başlat", settings.startsChannel) { on -> app.library.update { it.copy(startsChannel = on) } }
        SwitchRow("En iyi hesabı kendisi seçsin", options.picksBest) { set { copy(picksBest = it) } }
        CountRow("IPTV karşılaştırması", null) { navigator.open(Page.Compare) }

        ListTitle("Ön izleme")
        SwitchRow("Film ve Dizi'de ön izleme", options.previews) { set { copy(previews = it) } }
        SwitchRow("Ön izlemelerin sesi", options.previewSound) { set { copy(previewSound = it) } }
        SwitchRow("Radyoda çalan şarkılar", options.songs) { set { copy(songs = it) } }
        SwitchRow("Radyo sekmesine gelince çalsın", options.radioStarts) { set { copy(radioStarts = it) } }
        for ((section, title) in listOf(CardSection.Home to "Ana sayfa", CardSection.Movie to "Film", CardSection.Series to "Dizi", CardSection.Discover to "Keşfet", CardSection.Radio to "Radyo", CardSection.Camera to "Kamera"))
            Choices("Geçiş süresi: $title", section.choices, options.pace(section), section::title) { set { copy(cardPaces = cardPaces + (section.id to it)) } }

        ListTitle("Tampon")
        Choices("Oynatma kararlılığı", Stability.entries, options.stability, { it.title }) { set { with(it) } }
        Choices("Başlangıç tamponu", PlayOptions.startBuffers, options.startBuffer, { if (it == 0) "Yok (en hızlı)" else "$it sn" }) { set { withStart(it) } }
        Hint("Kanal açılırken seçtiğin saniye kadar yayın biriktirilir. Kanal daha geç açılır ama internet dalgalanınca daha az donar. İki ayar birbirine bağlıdır.")

        ListTitle("Yayın")
        SwitchRow("Temiz kanal açılışı (Canlı TV)", options.cleanOpening) { set { copy(cleanOpening = it) } }
        Choices("Canlı yayın akış formatı", listOf(false, true), options.hlsFirst, { if (it) "HLS (.m3u8)" else "MPEG-TS (.ts)" }) { set { copy(hlsFirst = it) } }
        Choices("Video kod çözücü", Decoder.entries, options.decoder, { it.title }) { set { copy(decoder = it) } }
        SwitchRow("Deinterlace filtresi (VLC ile, çok işlem gücü ister)", options.deinterlaces) { set { copy(deinterlaces = it) } }
    }
}

/** DNS, oynatıcı adı ve yenileme sıklıkları. */
@Composable
fun ConnectionScreen(app: OlcStreamApp, navigator: Navigator) {
    val options by app.library.options.collectAsStateWithLifecycle()
    var agent by remember { mutableStateOf(options.agent) }
    var address by remember { mutableStateOf(options.customDns) }
    SettingsPage("Bağlantı ve yenileme", navigator) {
        Choices("Listeleri yenile", listOf(0, 1, 3, 6, 12, 24), options.refreshHours, { if (it == 0) "Her açılışta" else "$it saatte bir" }) { value -> app.library.updateOptions { it.copy(refreshHours = value) } }
        Choices("Yayın akışı adreslerini yenile", listOf(0, 3, 6, 12, 24), options.guideHours, { if (it == 0) "Günde bir" else "$it saatte bir" }) { value -> app.library.updateOptions { it.copy(guideHours = value) } }
        CountRow("Kendi yayın akışı adreslerim (EPG)", null) { navigator.open(Page.OwnGuide) }
        ListTitle("DNS")
        val dns = SecureDns.of(options.dns)
        for (choice in SecureDns.entries) Option(choice.title, dns == choice, first = dns == choice) { app.library.updateOptions { it.copy(dns = choice.id) } }
        if (dns == SecureDns.Custom) Field(address, { address = it; if (SecureDns.address(it) != null) app.library.updateOptions { old -> old.copy(customDns = it) } }, "DoH adresi", KeyboardType.Uri, "https://ornek.com/dns-query") { }
        Hint("Sunucu adı bulunamayan hesaplarda başka bir DNS dene. VLC ile açılan yayınlar cihazın DNS'ini kullanır.")
        ListTitle("Oynatıcı adı (User-Agent)")
        Field(agent, { text -> agent = text.filter { it in ' '..'~' }; app.library.updateOptions { it.copy(agent = agent.trim()) } }, "Boşsa OlcStream", placeholder = "OlcStream") { }
        Hint("Bazı sağlayıcılar yalnızca belirli bir oynatıcı adını kabul eder. Hesaba özel ad, hesabın kendi sayfasında yazılır.")
    }
}

@Composable
fun OwnGuideScreen(app: OlcStreamApp, navigator: Navigator) {
    val addresses by app.library.guide.addresses.collectAsStateWithLifecycle()
    val notes by app.library.guide.notes.collectAsStateWithLifecycle()
    var text by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    fun add() {
        val address = text.trim()
        problem = if (address.toHttpUrlOrNull() == null) "Adres http veya https ile başlamalı." else if (address in addresses) "Bu adres zaten ekli." else null
        if (problem == null) { app.library.guide.set(addresses + address); text = "" }
    }
    SettingsPage("Yayın akışı adresleri", navigator) {
        Hint("Hesabın yayın akışı vermediği kanallarda bu adreslere (XMLTV) sırayla bakılır.")
        addresses.forEachIndexed { index, address ->
            FramedCard {
                Column(Modifier.weight(1f)) {
                    Text(address.toHttpUrlOrNull()?.host ?: "Adres", fontWeight = FontWeight.Medium)
                    Hint(notes[address] ?: "Alınıyor")
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (index > 0) OutlinedButton({ app.library.guide.set(addresses.toMutableList().apply { add(index - 1, removeAt(index)) }) }, Modifier.tvFocus(CircleShape)) { Text("Yukarı al") }
                OutlinedButton({ app.library.guide.set(addresses - address) }, Modifier.tvFocus(CircleShape)) { Text("Kaldır") }
            }
        }
        Field(text, { text = it }, "Yayın akışı adresi", KeyboardType.Uri, "https://ornek.com/epg.xml.gz", ::add)
        problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        Button(::add, Modifier.fillMaxWidth().tvFocus(CircleShape), enabled = text.isNotBlank()) { Text("Ekle") }
        if (addresses.isNotEmpty()) OutlinedButton({ app.library.guide.refreshIfStale(force = true) }, Modifier.fillMaxWidth().tvFocus(CircleShape)) { Text("Şimdi yenile") }
    }
}

/** Hesapların izlerken ölçülen hızı, görüntüsü ve takılmaları, en iyisi başta. */
@Composable
fun CompareScreen(app: OlcStreamApp, navigator: Navigator) {
    val accounts by app.library.accounts.collectAsStateWithLifecycle()
    val records by app.library.records.collectAsStateWithLifecycle()
    val ranked = remember(accounts, records) { AccountRecord.ranked(accounts.filter { app.library.count(it, MediaKind.Live) > 0 }) { records[it.id] ?: AccountRecord() } }
    val measured = ranked.count { records[it.id]?.isMeasured == true }
    SettingsPage("IPTV karşılaştırması", navigator) {
        ranked.forEachIndexed { index, account ->
            val record = records[account.id] ?: AccountRecord()
            FramedCard(isSelected = measured > 1 && index == 0) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row {
                        Text(account.name, Modifier.weight(1f), fontWeight = FontWeight.Bold)
                        if (measured > 1 && index == 0) Text("En iyisi", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold) else if (!record.isMeasured) Hint("Ölçülüyor")
                    }
                    Row {
                        for ((title, value) in listOf("Açılış" to record.seconds?.let { "%.1f sn".format(it) }, "Görüntü" to record.picture, "Takılma" to record.stalls.takeIf { record.opened > 0 }?.toString(), "Açılmayan" to record.failures.takeIf { record.opened + record.failures > 0 }?.toString()))
                            Column(Modifier.weight(1f)) { Hint(title); Text(value ?: "–", Modifier.padding(horizontal = 4.dp), fontWeight = FontWeight.Medium) }
                    }
                }
            }
        }
        Hint("Kanal izledikçe ölçülür, her hesaptan en az ${AccountRecord.ENOUGH} kanal açılınca karşılaştırılır. Az takılan önde gelir, sonra hızlı açılan, sonra görüntüsü iyi olan.")
        OutlinedButton(app.library::clearRecords, Modifier.fillMaxWidth().tvFocus(CircleShape, first = true)) { Text("Ölçümleri sıfırla") }
    }
}
