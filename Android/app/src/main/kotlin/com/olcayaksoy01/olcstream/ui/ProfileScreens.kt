package com.olcayaksoy01.olcstream.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.olcayaksoy01.olcstream.OlcStreamApp
import com.olcayaksoy01.olcstream.core.Profile
import java.util.UUID
import kotlinx.coroutines.launch

@Composable
private fun ProfileBadge(profile: Profile, size: Int = 44) = Box(Modifier.size(size.dp).background(Color(profile.tint), CircleShape), Alignment.Center) { Text(profile.emoji, fontSize = (size * 0.5f).sp) }

@Composable
fun ProfilesScreen(app: OlcStreamApp, navigator: Navigator) {
    val profiles by app.library.profiles.collectAsStateWithLifecycle()
    val active by app.library.profile.collectAsStateWithLifecycle()
    var asks by remember { mutableStateOf(app.library.asksProfile) }
    SettingsPage("Profiller", navigator) {
        for (profile in profiles) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            FramedCard(Modifier.weight(1f), isSelected = profile.id == active.id, onClick = { app.library.scope.launch { app.library.openProfile(profile.id) } }, first = profile.id == active.id) {
                ProfileBadge(profile)
                Text(profile.name, Modifier.weight(1f), fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (profile.id == active.id) Icon(Icons.Rounded.Check, "Açık profil", tint = MaterialTheme.colorScheme.primary)
            }
            BarButton(Icons.Rounded.Edit, "${profile.name} profilini düzenle") { navigator.open(Page.ProfileEdit(profile)) }
        }
        FramedCard(onClick = { navigator.open(Page.ProfileEdit(Profile(UUID.randomUUID().toString(), "", "😎", profiles.size % Profile.COLORS.size))) }) {
            Icon(Icons.Rounded.Add, null, tint = MaterialTheme.colorScheme.primary)
            Text("Profil ekle", Modifier.weight(1f), fontSize = 16.sp)
        }
        Hint("Her profilin favorileri ve izledikleri ayrıdır. Hesaplar, ayarlar ve radyo favorileri ortaktır. Trakt yalnızca ilk profile bağlıdır.")
        SwitchRow("Açılışta profil sor", asks) { asks = it; app.library.asksProfile = it }
        Hint("En az iki profil olunca uygulama açılırken kimin izlediğini sorar.")
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ProfileEditScreen(app: OlcStreamApp, navigator: Navigator, old: Profile) {
    val isNew = remember { app.library.profiles.value.none { it.id == old.id } }
    var profile by remember { mutableStateOf(old) }
    var deletes by remember { mutableStateOf(false) }
    fun save() { if (profile.name.isNotBlank()) { app.library.save(profile.copy(name = profile.name.trim())); navigator.back() } }
    SettingsPage(if (isNew) "Yeni profil" else "Profili düzenle", navigator) {
        Box(Modifier.fillMaxWidth(), Alignment.Center) { ProfileBadge(profile, 96) }
        Field(profile.name, { profile = profile.copy(name = it) }, "Ad") { save() }
        WorkButton("Kaydet", false, profile.name.isNotBlank()) { save() }
        ListTitle("Renk")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Profile.COLORS.forEachIndexed { index, color ->
                Box(Modifier.size(46.dp).background(Color(color), CircleShape).then(if (profile.color == index) Modifier.border(3.dp, MaterialTheme.colorScheme.onSurface, CircleShape) else Modifier)
                    .semantics { contentDescription = "Renk ${index + 1}" }.tap(CircleShape) { profile = profile.copy(color = index) })
            }
        }
        ListTitle("Simge")
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for (emoji in Profile.EMOJIS) Box(
                Modifier.size(50.dp).background(if (profile.emoji == emoji) MaterialTheme.colorScheme.primary.copy(alpha = 0.3f) else Color.Transparent, CardShape).tap(CardShape) { profile = profile.copy(emoji = emoji) },
                Alignment.Center) { Text(emoji, fontSize = 26.sp) }
        }
        if (!isNew && !old.isMain) CountRow("Profili sil", null) { deletes = true }
    }
    if (deletes) AlertDialog(
        { deletes = false }, title = { Text("Profil silinsin mi?") }, text = { Text("Bu profilin favorileri ve izledikleri de silinir.") },
        confirmButton = { TextButton({ deletes = false; app.library.delete(old); navigator.back() }) { Text("Profili sil", color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton({ deletes = false }) { Text("Vazgeç") } })
}

/** "Açılışta profil sor" açıkken ilk görünen sayfa. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ProfileChooser(app: OlcStreamApp) {
    val profiles by app.library.profiles.collectAsStateWithLifecycle()
    val active by app.library.profile.collectAsStateWithLifecycle()
    val place = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { place.requestFocus() } }
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background), Alignment.Center) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(32.dp), Arrangement.spacedBy(32.dp), Alignment.CenterHorizontally) {
            Text("Kim izliyor?", fontSize = 30.sp, fontWeight = FontWeight.Bold)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(20.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                for (profile in profiles) Column(
                    Modifier.width(132.dp).then(if (profile.id == active.id) Modifier.focusRequester(place) else Modifier)
                        .tap(CardShape) { app.library.scope.launch { app.library.openProfile(profile.id); app.library.isChoosingProfile.value = false } }.padding(12.dp),
                    Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                    ProfileBadge(profile, 96)
                    Text(profile.name, fontSize = 17.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}
