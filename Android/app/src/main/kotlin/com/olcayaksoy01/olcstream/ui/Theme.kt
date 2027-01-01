package com.olcayaksoy01.olcstream.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import com.olcayaksoy01.olcstream.data.Settings
import com.olcayaksoy01.olcstream.data.ThemeMode

/** Menü renkleri, iPhone sürümündekilerle aynı. */
enum class Tint(val id: String, val title: String, val light: Long, val dark: Long) {
    Purple("mor", "Mor", 0xFF7B3FF2, 0xFFA98CFF), Blue("mavi", "Mavi", 0xFF0A66E0, 0xFF5AB0FF), Red("kirmizi", "Kırmızı", 0xFFD0182B, 0xFFFF6B74),
    Green("yesil", "Yeşil", 0xFF0B7D43, 0xFF3FDC85), Orange("turuncu", "Turuncu", 0xFFB84A00, 0xFFFFA040), Pink("pembe", "Pembe", 0xFFCB1478, 0xFFFF77BE),
    Gold("altin", "Altın", 0xFF8A6100, 0xFFF5CC4A), Turquoise("turkuaz", "Turkuaz", 0xFF007A78, 0xFF3FE0D4), Navy("lacivert", "Lacivert", 0xFF1B3A9E, 0xFF8FA8FF),
    Burgundy("bordo", "Bordo", 0xFF8E0F2E, 0xFFFF7A99), Lilac("lila", "Lila", 0xFF7A4BC8, 0xFFD3B5FF), Silver("gumus", "Gümüş", 0xFF5A6272, 0xFFC9CFDB);

    companion object { fun of(id: String) = entries.firstOrNull { it.id == id } ?: Purple }
}

@Composable
fun Settings.isDark() = when (theme) {
    // Televizyonlar karanlık odada kullanılır, açıkça seçilmedikçe koyu gelir.
    ThemeMode.System -> isSystemInDarkTheme() || (isTv ?: LocalContext.current.isTelevision())
    ThemeMode.Light -> false
    ThemeMode.Dark -> true
}

@Composable
fun OlcTheme(settings: Settings, isDark: Boolean = settings.isDark(), content: @Composable () -> Unit) {
    val tint = Tint.of(settings.color).let { Color(if (isDark) it.dark else it.light) }
    val onTint = if (tint.luminance() > 0.35f) Color(0xFF111114) else Color.White
    val colors = if (isDark) darkColorScheme(
        primary = tint, onPrimary = onTint, secondary = tint, primaryContainer = tint.copy(alpha = 0.22f), onPrimaryContainer = Color.White,
        secondaryContainer = tint.copy(alpha = 0.22f), onSecondaryContainer = Color.White,
        background = Color.Black, onBackground = Color.White, surface = Color.Black, onSurface = Color.White,
        surfaceContainer = Color(0xFF1C1C1E), surfaceContainerLow = Color(0xFF151517), surfaceContainerHigh = Color(0xFF2A2A2D), surfaceContainerHighest = Color(0xFF343438),
        surfaceVariant = Color(0xFF2A2A2D), onSurfaceVariant = Color(0xFFA9A9B2), outline = Color(0xFF54545C), outlineVariant = Color(0xFF333338),
    ) else lightColorScheme(
        primary = tint, onPrimary = onTint, secondary = tint, primaryContainer = tint.copy(alpha = 0.14f), onPrimaryContainer = Color(0xFF111114),
        secondaryContainer = tint.copy(alpha = 0.14f), onSecondaryContainer = Color(0xFF111114),
        background = Color(0xFFF2F2F7), onBackground = Color(0xFF111114), surface = Color(0xFFF2F2F7), onSurface = Color(0xFF111114),
        surfaceContainer = Color.White, surfaceContainerLow = Color.White, surfaceContainerHigh = Color(0xFFE6E6EC), surfaceContainerHighest = Color(0xFFDCDCE3),
        surfaceVariant = Color(0xFFE6E6EC), onSurfaceVariant = Color(0xFF5E5E68), outline = Color(0xFFA0A0AA), outlineVariant = Color(0xFFD8D8DF),
    )
    MaterialTheme(colors, content = content)
}
