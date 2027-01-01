package com.olcayaksoy01.olcstream.ui

import android.content.ActivityNotFoundException
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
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
import com.olcayaksoy01.olcstream.BuildConfig
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.Account
import com.olcayaksoy01.olcstream.core.AccountStatus
import com.olcayaksoy01.olcstream.core.MediaKind
import com.olcayaksoy01.olcstream.core.PhoneBackup
import com.olcayaksoy01.olcstream.core.SourceException
import com.olcayaksoy01.olcstream.data.PlayerChoice
import com.olcayaksoy01.olcstream.data.ThemeMode
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
private fun SettingsPage(title: String, navigator: Navigator, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().imePadding()) {
        TopBar(title, navigator::back)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(8.dp), content = content)
    }
}

@Composable
private fun Hint(text: String) = Text(text, Modifier.padding(horizontal = 4.dp), fontSize = 13.sp, lineHeight = 18.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun SwitchRow(title: String, isOn: Boolean, change: (Boolean) -> Unit) {
    FramedCard(onClick = { change(!isOn) }) {
        Text(title, Modifier.weight(1f))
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
                val note = problems[account.id] ?: if (account.isHidden) "Gizli" else if (account.isXtream) "Xtream" else "M3U listesi"
                Text(note, fontSize = 13.sp, color = if (account.id in problems) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        FramedCard(onClick = { navigator.open(Page.AddAccount()) }, first = accounts.isEmpty()) {
            Icon(Icons.Rounded.Add, null, tint = MaterialTheme.colorScheme.primary)
            Text("Hesap ekle", Modifier.weight(1f))
        }
        CountRow("iPhone yedeğinden hesapları al", null) { navigator.open(Page.Import) }

        ListTitle("Oynatıcı")
        for (choice in PlayerChoice.entries) Option(choice.title, settings.player == choice) { app.library.update { it.copy(player = choice) } }
        Hint("Otomatik önce cihazın kendi oynatıcısını (ExoPlayer) dener, açamadığı yayını VLC ile açar.")
        SwitchRow("Kategoriye girince kanalı başlat", settings.startsChannel) { on -> app.library.update { it.copy(startsChannel = on) } }
        SwitchRow("Sonraki bölüm kendiliğinden başlasın", settings.playsNext) { on -> app.library.update { it.copy(playsNext = on) } }

        ListTitle("Listeler")
        SwitchRow("Yetişkin kategorilerini gizle", settings.hidesAdult) { on -> app.library.update { it.copy(hidesAdult = on) } }

        ListTitle("Görünüm")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (mode in ThemeMode.entries) FilterChip(settings.theme == mode, { app.library.update { it.copy(theme = mode) } }, { Text(mode.title) }, Modifier.tvFocus(ChipShape))
        }
        val isTv = LocalIsTv.current
        SwitchRow("Televizyon görünümü (kumandayla kullanım)", isTv) { on -> app.library.update { it.copy(isTv = on) } }
        val isDark = settings.isDark()
        FlowRow(Modifier.padding(vertical = 4.dp), Arrangement.spacedBy(12.dp), Arrangement.spacedBy(12.dp)) {
            for (tint in Tint.entries) {
                val color = Color(if (isDark) tint.dark else tint.light)
                val isSelected = settings.color == tint.id
                Box(
                    Modifier.size(46.dp).clip(CircleShape).background(color).then(if (isSelected) Modifier.border(3.dp, MaterialTheme.colorScheme.onSurface, CircleShape) else Modifier)
                        .tap(CircleShape) { app.library.update { it.copy(color = tint.id) } }, Alignment.Center) {
                    if (isSelected) Icon(Icons.Rounded.Check, tint.title, tint = if (isDark) Color.Black else Color.White)
                }
            }
        }

        ListTitle("Hakkında")
        FramedCard {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Olc Stream ${BuildConfig.VERSION_NAME}", fontWeight = FontWeight.Medium)
                Text("Geliştiren: 01cay", fontSize = 14.sp)
                Hint("Uygulama hiçbir kanal, sunucu veya hesap içermez. Oynatıcılar: AndroidX Media3 ExoPlayer (Apache 2.0), VideoLAN libVLC (LGPL 2.1). Radyo listesi: Radio Browser.")
            }
        }
    }
}

@Composable
private fun Field(value: String, change: (String) -> Unit, label: String, type: KeyboardType = KeyboardType.Text, placeholder: String? = null, onDone: (() -> Unit)? = null) {
    OutlinedTextField(
        value, change, Modifier.fillMaxWidth().leavesWithArrows(), label = { Text(label) }, placeholder = placeholder?.let { { Text(it) } }, singleLine = true, shape = CardShape,
        keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, false, type, if (onDone == null) ImeAction.Next else ImeAction.Done),
        keyboardActions = doneActions(onDone))
}

/** Klavyedeki onay tuşu klavyeyi kapatır ve sayfanın düğmesine basılmış gibi çalışır. */
private fun doneActions(onDone: (() -> Unit)?) =
    if (onDone == null) KeyboardActions.Default else KeyboardActions(onDone = { defaultKeyboardAction(ImeAction.Done); onDone() })

@Composable
private fun PasswordField(value: String, change: (String) -> Unit, label: String, onDone: (() -> Unit)? = null) {
    var isVisible by remember { mutableStateOf(false) }
    OutlinedTextField(
        value, change, Modifier.fillMaxWidth().leavesWithArrows(), label = { Text(label) }, singleLine = true, shape = CardShape,
        visualTransformation = if (isVisible) VisualTransformation.None else PasswordVisualTransformation(),
        keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, false, KeyboardType.Password, ImeAction.Done),
        keyboardActions = doneActions(onDone),
        trailingIcon = { BarButton(if (isVisible) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility, if (isVisible) "Gizle" else "Göster") { isVisible = !isVisible } })
}

@Composable
private fun WorkButton(title: String, isWorking: Boolean, isEnabled: Boolean, onClick: () -> Unit) {
    Button(onClick, Modifier.fillMaxWidth().height(52.dp).tvFocus(CircleShape), enabled = isEnabled && !isWorking) {
        if (isWorking) CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp) else Text(title, fontSize = 16.sp)
    }
}

@Composable
fun AddAccountScreen(app: OlcStreamApp, navigator: Navigator, editing: String?) {
    val old = remember { editing?.let(app.library::account) }
    var isPlaylist by rememberSaveable { mutableStateOf(old?.isXtream == false) }
    var name by rememberSaveable { mutableStateOf(old?.name.orEmpty()) }
    var server by rememberSaveable { mutableStateOf(old?.server.orEmpty()) }
    var username by rememberSaveable { mutableStateOf(old?.username.orEmpty()) }
    // Parola ekran kapanınca saklanan bilgiye yazılmaz.
    var password by remember { mutableStateOf(old?.password.orEmpty()) }
    var playlist by remember { mutableStateOf(old?.playlist.orEmpty()) }
    var isWorking by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    fun save() {
        isWorking = true
        problem = null
        scope.launch {
            try {
                val id = old?.id ?: app.library.newId()
                val title = name.trim().ifEmpty { "Hesap ${app.library.accounts.value.size + 1}" }
                // Sağlayıcının verdiği liste bağlantısında hesap da yazar, film ve diziler de gelsin diye Xtream olarak eklenir.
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
                navigator.back()
            } catch (error: SourceException) {
                problem = error.message
            } finally {
                isWorking = false
            }
        }
    }

    val isReady = if (isPlaylist) playlist.isNotBlank() else server.isNotBlank() && username.isNotBlank() && password.isNotBlank()
    fun submit() { if (isReady && !isWorking) save() }

    SettingsPage(if (old == null) "Hesap ekle" else "Hesabı düzenle", navigator) {
        if (old == null) androidx.compose.foundation.layout.Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(!isPlaylist, { isPlaylist = false }, { Text("Xtream") }, Modifier.tvFocus(ChipShape, first = true))
            FilterChip(isPlaylist, { isPlaylist = true }, { Text("M3U bağlantısı") }, Modifier.tvFocus(ChipShape))
        }
        Field(name, { name = it }, "Hesaba vereceğin ad", placeholder = "Örneğin: Ev")
        if (isPlaylist) {
            Field(playlist, { playlist = it }, "Liste bağlantısı", KeyboardType.Uri, "http://sunucu.com/liste.m3u", ::submit)
        } else {
            Field(server, { server = it }, "Sunucu adresi", KeyboardType.Uri, "http://sunucu.com:8080")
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
                Text(if (account.isXtream) "Xtream hesabı" else "M3U listesi", fontWeight = FontWeight.Medium)
                status?.let { found ->
                    Text("Bitiş: " + (found.expiresAt?.let { SimpleDateFormat("d MMMM yyyy", Locale.forLanguageTag("tr")).format(Date(it * 1000)) } ?: "bildirilmemiş"))
                    found.maxConnections?.let { Text("Aynı anda $it cihaz, şu an ${found.activeConnections ?: 0} açık") }
                }
                val counts = MediaKind.entries.associateWith { kind -> app.library.count(account, kind) }
                Hint("${counts[MediaKind.Live]} kanal, ${counts[MediaKind.Movie]} film, ${counts[MediaKind.Series]} dizi")
                problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        }
        SwitchRow("Listelerde göster", !account.isHidden) { app.library.setHidden(account, !it) }
        CountRow("Bilgilerini düzenle", null) { navigator.open(Page.AddAccount(id)) }
        OutlinedButton({ asks = true }, Modifier.fillMaxWidth().tvFocus(CircleShape)) { Text("Hesabı sil", color = MaterialTheme.colorScheme.error) }
    }
    if (asks) AlertDialog(
        { asks = false }, title = { Text("${account.name} silinsin mi?") }, text = { Text("Bu hesabın favorileri ve kaldığın yerler de silinir.") },
        confirmButton = { TextButton({ asks = false; navigator.back(); app.library.remove(account) }) { Text("Sil") } },
        dismissButton = { TextButton({ asks = false }) { Text("Vazgeç") } })
}

/** iPhone'daki Ayarlar > Yedekle sayfasının verdiği dosyadan hesapları alır. */
@Composable
fun ImportScreen(app: OlcStreamApp, navigator: Navigator) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var file by remember { mutableStateOf<Uri?>(null) }
    var password by remember { mutableStateOf("") }
    var isWorking by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { file = it ?: file; message = null }
    SettingsPage("iPhone yedeğinden al", navigator) {
        Hint("iPhone'daki Olc Stream'de Ayarlar'dan yedek dosyası oluştur ve bu cihaza gönder. Xtream ve M3U hesapların alınır, yeniden yazman gerekmez.")
        OutlinedButton({
            // Televizyonların çoğunda dosya seçme ekranı yoktur.
            try { picker.launch(arrayOf("*/*")) } catch (_: ActivityNotFoundException) { message = "Bu cihazda dosya seçme ekranı yok. Hesabı Ayarlar > Hesap ekle ile yazabilirsin." }
        }, Modifier.fillMaxWidth().tvFocus(CircleShape, first = true)) { Text(if (file == null) "Yedek dosyasını seç" else "Dosya seçildi, değiştir") }
        PasswordField(password, { password = it }, "Yedek parolası")
        WorkButton("Hesapları al", isWorking, file != null && password.isNotEmpty()) {
            isWorking = true
            message = null
            scope.launch {
                message = try {
                    val result = withContext(Dispatchers.Default) {
                        val data = context.contentResolver.openInputStream(file!!)?.use { it.readBytes() } ?: throw SourceException("Dosya açılamadı.")
                        PhoneBackup.open(data, password)
                    }
                    val added = app.library.importAccounts(result.accounts)
                    "$added hesap eklendi, listeler alınıyor." + if (result.skipped > 0) " ${result.skipped} hesabın türü (Plex, Stalker gibi) Android'de henüz yok." else ""
                } catch (error: SourceException) {
                    error.message
                } catch (_: IOException) {
                    "Dosya açılamadı."
                } finally {
                    isWorking = false
                }
            }
        }
        message?.let { Text(it) }
    }
}
