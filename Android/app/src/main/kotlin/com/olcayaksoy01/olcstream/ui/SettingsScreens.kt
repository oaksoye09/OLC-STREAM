package com.olcayaksoy01.olcstream.ui
import android.content.ActivityNotFoundException
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.olcayaksoy01.olcstream.BuildConfig
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.Account
import com.olcayaksoy01.olcstream.core.AccountStatus
import com.olcayaksoy01.olcstream.core.AccountType
import com.olcayaksoy01.olcstream.core.Addon
import com.olcayaksoy01.olcstream.core.AppBackup
import com.olcayaksoy01.olcstream.core.Jellyfin
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.PhoneBackup
import com.olcayaksoy01.olcstream.core.Plex
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.core.Stalker
import com.olcayaksoy01.olcstream.data.PhoneReceiver
import com.olcayaksoy01.olcstream.data.PlayerChoice
import com.olcayaksoy01.olcstream.data.ThemeMode
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun SettingsPage(title: String, navigator: Navigator, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().imePadding()) {
        TopBar(title, navigator::back)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(8.dp), content = content)
    }
}

@Composable
fun Hint(text: String) = Text(text, Modifier.padding(horizontal = 4.dp), fontSize = 13.sp, lineHeight = 18.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
fun SwitchRow(title: String, isOn: Boolean, change: (Boolean) -> Unit) {
    FramedCard(onClick = { change(!isOn) }) {
        Text(title, Modifier.weight(1f), fontSize = 16.sp)
        Switch(isOn, null)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SettingsScreen(app: OlcStreamApp, navigator: Navigator) {
    val accounts by app.library.accounts.collectAsStateWithLifecycle()
    val settings by app.library.settings.collectAsStateWithLifecycle()
    val problems by app.library.problems.collectAsStateWithLifecycle()
    SettingsPage("Ayarlar", navigator) {
        ListTitle("Hesaplar")
        for (account in accounts) FramedCard(onClick = { navigator.open(Page.AccountInfo(account.id)) }, first = account === accounts.first()) {
            Column(Modifier.weight(1f)) {
                Text(account.name, fontWeight = FontWeight.Medium)
                val note = problems[account.id] ?: if (account.isHidden) "Gizli" else account.typeTitle
                Text(note, fontSize = 13.sp, color = if (account.id in problems) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        FramedCard(onClick = { navigator.open(Page.AddAccount()) }, first = accounts.isEmpty()) {
            Icon(Icons.Rounded.Add, null, tint = MaterialTheme.colorScheme.primary)
            Text("Hesap ekle", Modifier.weight(1f))
        }
        val options by app.library.options.collectAsStateWithLifecycle()
        SwitchRow("Hesap girişinde kategori sor", options.asksCategories) { on -> app.library.updateOptions { it.copy(asksCategories = on) } }
        CountRow("Yedeği yükle (iPhone veya Android)", null) { navigator.open(Page.Import) }

        CountRow("Yedekle", null) { navigator.open(Page.Backup) }
        if (accounts.isNotEmpty()) {
            val isRefreshing by app.library.isRefreshing.collectAsStateWithLifecycle()
            FramedCard(onClick = { app.library.refresh() }) {
                Column(Modifier.weight(1f)) {
                    Text(if (isRefreshing) "Listeler güncelleniyor" else "Şimdi güncelle")
                    app.library.lastRefresh.let { if (it > 0) Hint("Son güncelleme: " + SimpleDateFormat("d MMMM HH:mm", Locale.forLanguageTag("tr")).format(Date(it))) }
                }
                if (isRefreshing) CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
            }
        }

        ListTitle("Oynatma")
        CountRow("Oynatıcı, altyazı, Olc Enhance", null) { navigator.open(Page.PlayerSettings) }
        CountRow("Bağlantı ve yenileme (DNS, EPG)", null) { navigator.open(Page.Connection) }
        CountRow("IPTV karşılaştırması", null) { navigator.open(Page.Compare) }
        CountRow("Çoklu ekran", null) { navigator.open(Page.Screens) }
        CountRow("Videolarım", null) { navigator.open(Page.Saved) }

        ListTitle("Listeler")
        SwitchRow("Yetişkin kategorilerini gizle", settings.hidesAdult) { on -> app.library.update { it.copy(hidesAdult = on) } }

        var showsNews by remember { mutableStateOf(app.extras.showsNews) }
        SwitchRow("Açılınca yeni eklenenleri göster", showsNews) { showsNews = it; app.extras.showsNews = it }
        CountRow("Kategoriler: gizle, kilitle, sırala", null) { navigator.open(Page.Categories) }
        CountRow("Bildirimler", null) { navigator.open(Page.Alerts) }
        CountRow("Spor: takımlar ve ligler", null) { navigator.open(Page.SportsSettings) }
        CountRow("Hava durumu", null) { navigator.open(Page.WeatherSettings) }
        CountRow("Film bilgileri (TMDB)", null) { navigator.open(Page.TitleSettings) }
        CountRow("Trakt", null) { navigator.open(Page.Trakt) }
        CountRow("Çocuk modu", null) { navigator.open(Page.ChildSettings) }

        ListTitle("Görünüm")
        CountRow("Görünüm, yazı ve menü rengi", null) { navigator.open(Page.Appearance) }
        CountRow("Uygulama simgesi", null) { navigator.open(Page.Icons) }
        if (!LocalIsTv.current) CountRow("Widget'lar", null) { navigator.open(Page.Widgets) }

        val context = LocalContext.current
        ListTitle("Erişilebilirlik")
        SwitchRow("Ekran okuyucu (TalkBack) açıkken oynatıcı düğmelerini hep göster", options.spokenControls) { on -> app.library.updateOptions { it.copy(spokenControls = on) } }

        ListTitle("Gizlilik")
        var asks by remember { mutableStateOf(false) }
        HistoryChoices(app, MediaKind.entries)
        CountRow("İzleme geçmişini temizle", null) { asks = true }
        if (asks) AlertDialog(
            { asks = false }, title = { Text("Geçmiş temizlensin mi?") }, text = { Text("Kaldığın yerler, izlendi işaretleri ve son izlenen kanallar silinir. Favorilerin kalır.") },
            confirmButton = { TextButton({ asks = false; app.library.clearHistory() }) { Text("Temizle") } }, dismissButton = { TextButton({ asks = false }) { Text("Vazgeç") } })

        var resets by remember { mutableStateOf(false) }
        CountRow("Her şeyi sıfırla", null) { resets = true }
        if (resets) AlertDialog(
            { resets = false }, title = { Text("Her şey silinsin mi?") },
            text = { Text("Hesapların, favorilerin, izlediklerin ve bütün ayarların bu cihazdan silinir, geri alınamaz. Kaydettiğin yedek dosyaları kalır. Uygulama kapanır, açınca boş gelir.") },
            confirmButton = { TextButton({ (context.getSystemService(android.content.Context.ACTIVITY_SERVICE) as android.app.ActivityManager).clearApplicationUserData() }) { Text("Her şeyi sil ve kapat", color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ resets = false }) { Text("Vazgeç") } })

        ListTitle("Hakkında")
        FramedCard {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Olc Stream ${BuildConfig.VERSION_NAME}", fontWeight = FontWeight.Medium)
                Text("Geliştiren: 01cay", fontSize = 14.sp)
                Hint("Uygulama hiçbir kanal, sunucu veya hesap içermez. Oynatıcılar: AndroidX Media3 ExoPlayer (Apache 2.0), VideoLAN libVLC (LGPL 2.1), mpv ve FFmpeg ses çözücüsü (GPL 3). Radyo listesi: Radio Browser.")
            }
        }
    }
}

@Composable
fun Field(value: String, change: (String) -> Unit, label: String, type: KeyboardType = KeyboardType.Text, placeholder: String? = null, onDone: (() -> Unit)? = null) {
    OutlinedTextField(
        value, change, Modifier.fillMaxWidth().leavesWithArrows(), label = { Text(label) }, placeholder = placeholder?.let { { Text(it) } }, singleLine = true, shape = CardShape,
        keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, false, type, if (onDone == null) ImeAction.Next else ImeAction.Done),
        keyboardActions = doneActions(onDone))
}

/** Klavyedeki onay tuşu klavyeyi kapatır ve sayfanın düğmesine basılmış gibi çalışır. */
private fun doneActions(onDone: (() -> Unit)?) =
    if (onDone == null) KeyboardActions.Default else KeyboardActions(onDone = { defaultKeyboardAction(ImeAction.Done); onDone() })

@Composable
fun PasswordField(value: String, change: (String) -> Unit, label: String, onDone: (() -> Unit)? = null) {
    var isVisible by remember { mutableStateOf(false) }
    OutlinedTextField(
        value, change, Modifier.fillMaxWidth().leavesWithArrows(), label = { Text(label) }, singleLine = true, shape = CardShape,
        visualTransformation = if (isVisible) VisualTransformation.None else PasswordVisualTransformation(),
        keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Password, ImeAction.Done),
        keyboardActions = doneActions(onDone),
        trailingIcon = { BarButton(if (isVisible) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility, if (isVisible) "Gizle" else "Göster") { isVisible = !isVisible } })
}

@Composable
fun WorkButton(title: String, isWorking: Boolean, isEnabled: Boolean, onClick: () -> Unit) {
    Button(onClick, Modifier.fillMaxWidth().height(52.dp).tvFocus(CircleShape), enabled = isEnabled && !isWorking) {
        if (isWorking) CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp) else Text(title, fontSize = 16.sp)
    }
}

@Composable
fun AddAccountScreen(app: OlcStreamApp, navigator: Navigator, editing: String?) {
    val old = remember { editing?.let(app.library::account) }
    var isPlaylist by rememberSaveable { mutableStateOf(old != null && old.playlist != null) }
    var type by rememberSaveable { mutableStateOf(old?.type) }
    var pin by remember { mutableStateOf<Plex.Companion.Pin?>(null) }
    var name by rememberSaveable { mutableStateOf(old?.name.orEmpty()) }
    var server by rememberSaveable { mutableStateOf(old?.server.orEmpty()) }
    var username by rememberSaveable { mutableStateOf(old?.username.orEmpty()) }
    // Parola ekran kapanınca saklanan bilgiye yazılmaz.
    var password by remember { mutableStateOf(old?.password.orEmpty()) }
    var playlist by remember { mutableStateOf(old?.playlist.orEmpty()) }
    var isWorking by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    /** İstenirse yeni hesabın kategorileri hemen gösterilir. */
    fun leave(hasCategories: Boolean) {
        navigator.back()
        if (hasCategories && editing == null && app.library.options.value.asksCategories) navigator.open(Page.Categories)
    }
    fun save() {
        isWorking = true
        problem = null
        scope.launch {
            try {
                val id = old?.id ?: app.library.newId()
                val title = name.trim().ifEmpty { "Hesap ${app.library.accounts.value.size + 1}" }
                // Sağlayıcının verdiği liste bağlantısında hesap da yazar, film ve diziler de gelsin diye Xtream olarak eklenir.
                val typed = when (type) {
                    AccountType.Stalker -> Stalker.account(id, title, server, username)
                    AccountType.Media -> Jellyfin.signIn(id, title, server, username.trim(), password)
                    AccountType.Addon -> Addon.account(id, name.trim(), server)
                    AccountType.Plex, null -> null
                }
                if (typed != null) {
                    try { app.library.add(typed) } catch (error: SourceException) {
                        if (type != AccountType.Stalker || "://" in server) throw error
                        app.library.add(typed.copy(server = typed.server.replaceFirst("https://", "http://")))
                    }
                    leave(type == AccountType.Stalker)
                    return@launch
                }
                val account = if (isPlaylist) {
                    Account.fromPlaylistLink(id, title, playlist) ?: Account(id, title, playlist = playlist.trim())
                } else Account(id, title, Account.normalizedServer(server), username.trim(), password.trim())
                try {
                    app.library.add(account)
                } catch (error: SourceException) {
                    // Adres http:// yazılmadan girildiyse şifresiz bağlantı da denenir.
                    if (isPlaylist || "://" in server) throw error
                    app.library.add(account.copy(server = account.server.replaceFirst("https://", "http://")))
                }
                leave(true)
            } catch (error: SourceException) {
                problem = error.message
            } finally {
                isWorking = false
            }
        }
    }

    // Plex'e kendi sayfasında giriş yapılır, onaylanınca sunucular kendiliğinden eklenir.
    LaunchedEffect(type == AccountType.Plex) {
        if (type != AccountType.Plex) { pin = null; return@LaunchedEffect }
        try {
            val asked = Plex.pin()
            pin = asked
            while (true) {
                delay(3_000)
                val found = com.olcayaksoy01.olcstream.core.quietly { Plex.accounts(asked, app.library::newId) } ?: continue
                if (found.isEmpty()) { problem = "Plex hesabında sunucu bulunamadı."; break }
                isWorking = true
                for (account in found) try { app.library.add(account) } catch (error: SourceException) { problem = "${account.name}: ${error.message}" }
                isWorking = false
                if (problem == null) navigator.back()
                break
            }
        } catch (error: SourceException) { problem = error.message }
    }
    val isReady = if (type == AccountType.Plex) false else if (type == AccountType.Addon) server.isNotBlank() else if (type == AccountType.Stalker) server.isNotBlank() && username.isNotBlank()
        else if (type == AccountType.Media) server.isNotBlank() && username.isNotBlank() else if (isPlaylist) playlist.isNotBlank() else server.isNotBlank() && username.isNotBlank() && password.isNotBlank()
    fun submit() { if (isReady && !isWorking) save() }

    SettingsPage(if (old == null) "Hesap ekle" else "Hesabı düzenle", navigator) {
        if (old == null) @OptIn(ExperimentalLayoutApi::class) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(!isPlaylist && type == null, { isPlaylist = false; type = null }, { Text("Xtream") }, Modifier.tvFocus(ChipShape, first = true))
            FilterChip(isPlaylist, { isPlaylist = true; type = null }, { Text("M3U bağlantısı") }, Modifier.tvFocus(ChipShape))
            for (each in AccountType.entries) FilterChip(type == each, { isPlaylist = false; type = each; problem = null }, { Text(each.title) }, Modifier.tvFocus(ChipShape))
        }
        if (type == AccountType.Plex) {
            val address = pin?.page
            val context = LocalContext.current
            if (address != null) {
                Hint("Plex'in kendi sayfasında giriş yapıp onayla. Parolanı uygulama görmez, sunucuların kendiliğinden eklenir." + if (LocalIsTv.current) " Kodu telefonunun kamerasıyla okut." else "")
                if (LocalIsTv.current) QrCode(address, Modifier.size(190.dp)) else OutlinedButton({ context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(address))) }, Modifier.fillMaxWidth()) { Text("Plex sayfasını aç") }
            } else if (problem == null) Hint("Plex'e bağlanılıyor")
            if (isWorking) Hint("Kitaplıkların alınıyor")
            problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            return@SettingsPage
        }
        Field(name, { name = it }, "Hesaba vereceğin ad", placeholder = "Örneğin: Ev")
        if (isPlaylist) {
            Field(playlist, { playlist = it }, "Liste bağlantısı", KeyboardType.Uri, "http://sunucu.com/liste.m3u", ::submit)
        } else if (type == AccountType.Addon) {
            Field(server, { server = it }, "Eklenti adresi", KeyboardType.Uri, "https://ornek.com/manifest.json", ::submit)
        } else if (type == AccountType.Stalker) {
            Field(server, { server = it }, "Portal adresi", KeyboardType.Uri, "http://sunucu.com:8080/c")
            Field(username, { username = it }, "MAC adresi", placeholder = "00:1A:79:12:34:56", onDone = ::submit)
        } else {
            Field(server, { server = it }, "Sunucu adresi", KeyboardType.Uri, if (type == AccountType.Media) "192.168.1.10:8096" else "http://sunucu.com:8080")
            Field(username, { username = it }, "Kullanıcı adı")
            PasswordField(password, { password = it }, "Parola", ::submit)
        }
        problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        WorkButton("Kaydet", isWorking, isReady, ::save)
        if (isWorking) Hint("Hesap denetleniyor ve listeler alınıyor. Büyük hesaplarda bir dakikayı bulabilir.")
        Hint("Bilgiler yalnızca bu cihazda, şifreli saklanır. Birden fazla hesap ekleyebilirsin, kategorileri birleşir.")
    }
}

@Composable
fun AccountScreen(app: OlcStreamApp, navigator: Navigator, id: String) {
    val accounts by app.library.accounts.collectAsStateWithLifecycle()
    val problems by app.library.problems.collectAsStateWithLifecycle()
    val account = accounts.firstOrNull { it.id == id } ?: return
    var status by remember { mutableStateOf<AccountStatus?>(null) }
    var problem by remember { mutableStateOf(problems[id]) }
    var asks by remember { mutableStateOf(false) }
    LaunchedEffect(id) {
        if (account.isXtream) try { status = app.library.status(account); problem = null } catch (error: SourceException) { problem = error.message }
    }
    SettingsPage(account.name, navigator) {
        FramedCard {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(account.typeTitle, fontWeight = FontWeight.Medium)
                status?.let { found ->
                    Text("Bitiş: " + (found.expiresAt?.let { SimpleDateFormat("d MMMM yyyy", Locale.forLanguageTag("tr")).format(Date(it * 1000)) } ?: "bildirilmemiş"))
                    found.maxConnections?.let { Text("Aynı anda $it cihaz, şu an ${found.activeConnections ?: 0} açık") }
                }
                val counts = MediaKind.entries.associateWith { kind -> app.library.count(account, kind) }
                Hint("${counts[MediaKind.Live]} kanal, ${counts[MediaKind.Movie]} film, ${counts[MediaKind.Series]} dizi")
                problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        }
        val options by app.library.options.collectAsStateWithLifecycle()
        var agent by remember { mutableStateOf(options.agents[id].orEmpty()) }
        Field(agent, { text -> agent = text.filter { it in ' '..'~' }; app.library.updateOptions { it.copy(agents = if (agent.isBlank()) it.agents - id else it.agents + (id to agent.trim())) } }, "Bu hesaba özel oynatıcı adı (User-Agent)", placeholder = "Boşsa ayarlardaki") { }
        SwitchRow("Listelerde göster", !account.isHidden) { app.library.setHidden(account, !it) }
        if (accounts.size > 1) {
            if (account !== accounts.first()) CountRow("Yukarı taşı", null) { app.library.move(account, -1) }
            if (account !== accounts.last()) CountRow("Aşağı taşı", null) { app.library.move(account, 1) }
            Hint("Aynı içerik birkaç hesapta varsa önce üstteki hesaptan açılır.")
        }
        if (account.type == null || account.type == AccountType.Stalker) CountRow("Bilgilerini düzenle", null) { navigator.open(Page.AddAccount(id)) }
        OutlinedButton({ asks = true }, Modifier.fillMaxWidth().tvFocus(CircleShape)) { Text("Hesabı sil", color = MaterialTheme.colorScheme.error) }
    }
    if (asks) AlertDialog(
        { asks = false }, title = { Text("${account.name} silinsin mi?") }, text = { Text("Bu hesabın favorileri ve kaldığın yerler de silinir.") },
        confirmButton = { TextButton({ asks = false; navigator.back(); app.library.remove(account) }) { Text("Sil") } },
        dismissButton = { TextButton({ asks = false }) { Text("Vazgeç") } })
}

/** iPhone'daki yedek dosyasını alır. Dosya bu cihazdan seçilir ya da telefonun tarayıcısından Wi-Fi ile gönderilir. */
@Composable
fun ImportScreen(app: OlcStreamApp, navigator: Navigator) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val isTv = LocalIsTv.current
    var data by remember { mutableStateOf<ByteArray?>(null) }
    var password by remember { mutableStateOf("") }
    var isWorking by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var receiver by remember { mutableStateOf<PhoneReceiver?>(null) }
    // Televizyonda dosya seçmek zordur, adres hemen görünür. Telefonda ancak istenince açılır.
    var listens by remember { mutableStateOf(isTv) }
    DisposableEffect(listens) {
        val opened = if (listens) try { PhoneReceiver { file -> scope.launch { data = file; message = null } } } catch (_: IOException) { null } else null
        receiver = opened
        onDispose { opened?.close(); receiver = null }
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            message = null
            data = withContext(Dispatchers.IO) { try { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } } catch (_: IOException) { null } }
            if (data == null) message = "Dosya açılamadı."
        }
    }
    fun load() {
        val file = data ?: return
        isWorking = true
        message = null
        // Sayfadan çıkılsa da yarıda kalmaz.
        app.library.scope.launch {
            message = try {
                if (AppBackup.isBackup(file)) {
                    val own = withContext(Dispatchers.Default) { AppBackup.open(file, password) }
                    app.backup.restore(own)
                    app.backup.restart()
                }
                val backup = withContext(Dispatchers.Default) { PhoneBackup.open(file, password) }
                val added = app.library.restore(backup).also { app.weather.restore(backup.settings); app.sports.restore(backup.settings); app.extras.restore(backup.settings); app.notifier.restore(backup.settings) }
                password = ""
                listOfNotNull(
                    "Yedek yüklendi.", if (added > 0) "$added hesap eklendi." else "Hesapların zaten ekliydi.",
                    if (backup.skipped > 0) "${backup.skipped} hesabın türü burada henüz açılmıyor." else null).joinToString(" ")
            } catch (error: SourceException) {
                error.message
            } catch (_: IOException) {
                "Yedek cihaza yazılamadı."
            } finally {
                isWorking = false
            }
        }
    }
    SettingsPage("Yedeği yükle", navigator) {
        Hint("iPhone yedeği buradakilere eklenir. Android yedeği ise buradaki hesap ve ayarların yerine geçer, ardından uygulama yeniden açılır.")
        Hint("iPhone'daki Olc Stream'de Ayarlar'dan yedek dosyası oluştur. Hesapların, favorilerin, kaldığın yerler ve kanal sıran alınır.")
        val address = receiver?.address
        if (data == null && listens) FramedCard {
            if (address == null) Text("Bu cihaz Wi-Fi'ye bağlı değil.")
            else {
                QrCode(address, Modifier.size(150.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("iPhone'unun kamerasını koda tut ya da Safari'de bu adresi aç, sonra yedek dosyanı seç:")
                    Text(address, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                    Hint("İki cihaz aynı Wi-Fi'de olmalı. Dosya şifreli gider, adres bu sayfa kapanınca geçersiz olur.")
                }
            }
        }
        if (!listens) OutlinedButton({ listens = true }, Modifier.fillMaxWidth().tvFocus(CircleShape)) { Text("Başka telefondan Wi-Fi ile gönder") }
        OutlinedButton({
            // Televizyonların çoğunda dosya seçme ekranı yoktur.
            try { picker.launch(arrayOf("*/*")) } catch (_: ActivityNotFoundException) { message = "Bu cihazda dosya seçme ekranı yok. Dosyayı yukarıdaki adresten gönder."; listens = true }
        }, Modifier.fillMaxWidth().tvFocus(CircleShape, first = true)) { Text(if (data == null) "Bu cihazdaki dosyayı seç" else "Yedek alındı, değiştir") }
        if (data != null) {
            PasswordField(password, { password = it }, "Yedeğin parolası") { if (password.isNotEmpty() && !isWorking) load() }
            WorkButton("Yedeği yükle", isWorking, password.isNotEmpty(), ::load)
            if (isWorking) Hint("Yedek açılıyor ve listeler alınıyor. Birkaç dakika sürebilir.")
        }
        message?.let { Text(it) }
    }
}

@Composable
fun QrCode(text: String, modifier: Modifier) {
    val matrix = remember(text) { QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, mapOf(EncodeHintType.MARGIN to 2)) }
    Canvas(modifier.background(Color.White)) {
        val cell = size.width / matrix.width
        for (x in 0 until matrix.width) for (y in 0 until matrix.height) {
            if (matrix[x, y]) drawRect(Color.Black, Offset(x * cell, y * cell), Size(cell + 0.5f, cell + 0.5f))
        }
    }
}
