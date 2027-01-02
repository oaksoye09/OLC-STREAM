package com.olcayaksoy01.olcstream.ui

import com.olcayaksoy01.olcstream.core.searchKey

/** Aranabilen bir ayar sayfası ve içindeki ayarlar. */
class SettingsEntry(val title: String, val page: Page, private val onTv: Boolean? = null, vararg val topics: String) {
    fun isShown(isTv: Boolean) = onTv == null || onTv == isTv
}

private val settingsEntries = listOf(
    SettingsEntry("Hesaplar", Page.Accounts, null, "Hesap ekle", "IPTV karşılaştırması", "Listeleri yenile", "Yayın akışını (EPG) yenile", "Şimdi güncelle", "Hesap girişinde kategori sor", "DNS sunucusu"),
    SettingsEntry("Kategoriler", Page.Categories, null, "Kategori gizle", "Kategori sırası"),
    SettingsEntry("Profiller", Page.Profiles, null, "Profil ekle", "Açılışta profil sor"),
    SettingsEntry("Çocuk modu", Page.ChildSettings, null, "Ebeveyn şifresi", "Günlük süre sınırı", "Kategori kilidi"),
    SettingsEntry("Eklentiler", Page.Addons, null, "Eklenti ekle"),
    SettingsEntry("Oynatıcı", Page.Players, null, "ExoPlayer", "VLC", "mpv", "Film ve dizileri şununla aç", "Just Player"),
    SettingsEntry(
        "Oynatma ve Canlı TV", Page.PlayerSettings, null, "Olc Enhance görüntü iyileştirme", "Küçük pencere (PiP)", "Ekran kilitliyken ses", "Oynatıcı düğmeleri", "Jeneriği / özeti atla düğmesi", "Sonraki bölüm",
        "Atlama süresi", "Oynatıcıyı yatay başlat", "Ses dili", "Sessizde otomatik altyazı", "Türler menüsü", "Film bilgi barı", "Yayın akışı adresleri", "User-Agent", "Canlı TV açılışı", "Kanalı kendiliğinden başlat",
        "Ön izleme", "Ön izlemelerin sesi", "Başlangıç tamponu (buffer)", "Temiz kanal açılışı", "Canlı yayın akış formatı", "Açılış animasyonu"),
    SettingsEntry("Saat ve hava durumu", Page.WeatherSettings, null, "Saati göster", "Tarihi göster", "Hava durumunu göster", "İzlerken yeri", "Hava kaynağı", "Hava anahtarları", "Bağlantı bilgisini göster", "Bağlantı bilgisi konumu"),
    SettingsEntry("Altyazı", Page.Subtitles, null, "Yazı boyutu", "Yazı rengi", "Yazı tipi", "Harf kenarı", "Konum", "Altyazıyı sesli oku", "Arama dili"),
    SettingsEntry("Film bilgisi", Page.TitleSettings, null, "TMDB anahtarı"),
    SettingsEntry("Listeler", Page.Lists, null, "Favorileri sırala", "Sporlar ve ligler", "Başlıkları sadeleştir", "Silinecek kelimeler"),
    SettingsEntry("Trakt", Page.Trakt, null, "Trakt hesabı", "İzleme geçmişi eşitleme"),
    SettingsEntry("Görünüm", Page.Appearance, null, "Arayüz", "Yeni", "Klasik", "Tema", "Arka plan rengi", "Ekran tasarımı", "Ana sayfa tasarımı", "Gece modu", "Yazı stili", "Yazı boyutu", "Afiş boyutu", "Dizi bölümleri", "Menü rengi"),
    SettingsEntry("Ana sayfa", Page.HomeRows, null, "Sade ana sayfa", "Ana sayfa satırları", "Ana sayfaya kategori ekle", "Hesap durumu"),
    SettingsEntry("Sekmeler", Page.Tabs, null, "Sekme çubuğu", "Sekme ekle", "Keşfet sekmesi", "Sekme sırası"),
    SettingsEntry("Uygulama simgesi", Page.Icons, null, "Simge değişimi", "Otomatik simge"),
    SettingsEntry("Simge menüsü", Page.IconMenuPage, false, "Simgeye basılı tutunca çıkan menü"),
    SettingsEntry("Bildirimler", Page.Alerts, null, "Yaklaşan yağmur ve kar", "Şiddetli hava uyarıları", "Dizilerin yeni bölümleri", "Yeni eklenen filmler", "Maç bildirimleri"),
    SettingsEntry("Erişilebilirlik", Page.Accessibility, null, "TalkBack", "Oynatıcı düğmeleri kalsın"),
    SettingsEntry("Televizyon ve ekran koruyucu", Page.Television, true, "Ekran koruyucuyu şimdi aç", "Ekran koruyucunun resimleri"),
    SettingsEntry("Widget'lar", Page.Widgets, false, "Widget ekle"),
    SettingsEntry("Yedekle ve geri yükle", Page.Backup, null, "Yedek al", "Otomatik yedek", "Yedekten dön"),
    SettingsEntry("Hakkında", Page.About, null, "Sürüm"))

/** Yazılan sözlerin hepsini adında ya da bir ayarında taşıyan sayfalar, uyan ayarlarıyla. */
fun foundSettings(query: String, isTv: Boolean): List<Pair<SettingsEntry, List<String>>> {
    val words = query.searchKey.split(' ').filter { it.isNotEmpty() }
    fun fits(name: String) = name.searchKey.let { key -> words.all { it in key } }
    return if (words.isEmpty()) emptyList() else settingsEntries.filter { it.isShown(isTv) }.mapNotNull { entry ->
        val topics = entry.topics.filter(::fits)
        if (topics.isEmpty() && !fits(entry.title)) null else entry to topics
    }
}
