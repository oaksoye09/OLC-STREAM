import StreamCore
import SwiftUI

/// Ayarlar'da arama: yazılan söz hangi sayfadaysa o sayfa çıkar.
struct SettingsSearch: ViewModifier {
    @State private var query = ""

    func body(content: Content) -> some View {
        let key = query.searchKey
        Group {
            if key.isEmpty {
                content
            } else {
                results(key)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: tr("Ayarlarda ara"))
    }

    @ViewBuilder
    private func results(_ key: String) -> some View {
        let words = key.split(separator: " ")
        let found = SettingsPage.allCases.compactMap { page -> Found? in
            let names = page.topics.filter { topic in
                let name = topic.searchKey
                return words.allSatisfy { name.contains($0) }
            }
            let isNamed = words.allSatisfy { page.title.searchKey.contains($0) }
            return names.isEmpty && !isNamed ? nil : Found(page: page, topics: names)
        }
        if found.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            List(found) { entry in
                NavigationLink { entry.page.destination } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.page.title)
                            if !entry.topics.isEmpty {
                                Text(entry.topics.prefix(3).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: entry.page.symbol)
                    }
                }
            }
        }
    }

    private struct Found: Identifiable {
        let page: SettingsPage
        let topics: [String]
        var id: SettingsPage { page }
    }
}

private enum SettingsPage: CaseIterable {
    case accounts, categories, profiles, child, addons, playback, clock, subtitles, titles, lists, trakt
    case language, appearance, home, tabs, icon, iconMenu, notifications, accessibility, backup

    var title: String {
        switch self {
        case .accounts: tr("Hesaplar")
        case .categories: tr("Kategoriler")
        case .profiles: tr("Profiller")
        case .child: tr("Çocuk modu")
        case .addons: tr("Eklentiler")
        case .playback: tr("Oynatma ve Canlı TV")
        case .clock: tr("Saat ve hava durumu")
        case .subtitles: tr("Altyazı")
        case .titles: tr("Film bilgisi")
        case .lists: tr("Listeler")
        case .trakt: "Trakt"
        case .language: tr("Dil")
        case .appearance: tr("Görünüm")
        case .home: tr("Ana sayfa")
        case .tabs: tr("Sekme çubuğu")
        case .icon: tr("Uygulama simgesi")
        case .iconMenu: tr("Simge menüsü")
        case .notifications: tr("Bildirimler")
        case .accessibility: tr("Erişilebilirlik")
        case .backup: tr("Yedekle ve geri yükle")
        }
    }

    var symbol: String {
        switch self {
        case .accounts: "person.2"
        case .categories: "square.grid.2x2"
        case .profiles: "person.crop.circle"
        case .child: "figure.and.child.holdinghands"
        case .addons: "puzzlepiece.extension"
        case .playback: "play.tv"
        case .clock: "cloud.sun"
        case .subtitles: "captions.bubble"
        case .titles: "film"
        case .lists: "list.bullet.rectangle"
        case .trakt: "checkmark.rectangle.stack"
        case .language: "globe"
        case .appearance: "paintpalette"
        case .home: "house"
        case .tabs: "dock.rectangle"
        case .icon: "app"
        case .iconMenu: "hand.tap"
        case .notifications: "bell"
        case .accessibility: "accessibility"
        case .backup: "externaldrive"
        }
    }

    /// Sayfanın içindeki ayarlar.
    var topics: [String] {
        switch self {
        case .accounts:
            [tr("Hesap ekle"), tr("Hesap sırası"), tr("Hesap karşılaştırma"), tr("Listeleri yenile"), tr("Yayın akışını (EPG) yenile"), tr("Şimdi güncelle"), tr("Hesap girişinde kategori sor")]
        case .categories: [tr("Kategori gizle"), tr("Kategori sırası")]
        case .profiles: [tr("Profil ekle"), tr("Açılışta profil sor")]
        case .child: [tr("Ebeveyn şifresi"), tr("Günlük süre sınırı"), tr("Kategori kilidi")]
        case .addons: [tr("Eklenti ekle")]
        case .playback:
            [
                tr("Oynatıcı"), tr("Oynatıcı düğmeleri"), tr("Jeneriği / özeti atla düğmesi"), tr("Sonraki bölüm"), tr("Sessizde otomatik altyazı"), tr("Küçük pencere (PiP)"),
                tr("Ekran kilitliyken ses"), tr("Atlama süresi"), tr("Oynatıcıyı yatay başlat"), tr("Ses dili"), tr("Türler menüsü"), tr("Film bilgi barı"), tr("Canlı TV açılışı"),
                tr("Kanalı kendiliğinden başlat"), tr("Ön izleme"), tr("Ön izlemelerin sesi"), tr("Başlangıç tamponu (buffer)"), tr("Oynatma kararlılığı"), tr("Temiz kanal açılışı"),
                tr("Canlı yayın akış formatı"), tr("Video kod çözücü"), tr("Deinterlace filtresi"), tr("EPG vurgu rengi"), tr("Ülke seç"), tr("Kendi yayın akışların"), tr("Açılış animasyonu"), tr("Olc Enhance görüntü iyileştirme"),
            ]
        case .clock: [tr("Saati göster"), tr("Tarihi göster"), tr("Hava durumunu göster"), tr("İzlerken yeri"), tr("Hava kaynağı"), tr("Bağlantı bilgisini göster"), tr("Bağlantı bilgisi konumu")]
        case .subtitles: [tr("Yazı boyutu"), tr("Yazı rengi"), tr("Yazı tipi"), tr("Harf kenarı"), tr("Konum"), tr("Altyazıyı sesli oku"), tr("Altyazı")]
        case .titles: [tr("TMDB anahtarı")]
        case .lists: [tr("Favorileri sırala"), tr("Başlıkları sadeleştir"), tr("Silinecek kelimeler")]
        case .trakt: [tr("Trakt hesabı"), tr("İzleme geçmişi eşitleme")]
        case .language: [tr("Uygulama dili"), "Language", "English", "Deutsch", "Español", "Русский", "العربية", "Português", "Български"]
        case .appearance:
            [tr("Arayüz"), tr("Yeni"), tr("Klasik"), tr("Tema"), tr("Arka plan rengi"), tr("Ekran tasarımı"), tr("Ana sayfa tasarımı"), tr("Gece modu"), tr("Yazı stili"), tr("Yazı boyutu"), tr("Afiş boyutu"), tr("Dizi bölümleri"), tr("Menü rengi")]
        case .home: [tr("Sade ana sayfa modu"), tr("Favori takımım"), tr("Bugün canlıda"), tr("Günün popüler maçları"), tr("Ana sayfa satırları"), tr("Ana sayfaya kategori ekle"), tr("Hesap durumu"), tr("Hesap kapsülleri")]
        case .tabs: [tr("Sekme ekle"), tr("Keşfet sekmesi"), tr("Sekme sırası")]
        case .icon: [tr("Simge değişimi"), tr("Otomatik simge")]
        case .iconMenu: [tr("Simgeye basılı tutunca çıkan menü")]
        case .notifications: [tr("Yaklaşan yağmur ve kar"), tr("Şiddetli hava uyarıları"), tr("Dizilerin yeni bölümleri"), tr("Yeni eklenen filmler")]
        case .accessibility: ["VoiceOver", tr("Oynatıcı düğmeleri kalsın")]
        case .backup: [tr("Yedek al"), tr("Otomatik yedek"), tr("Yedekten dön"), "pCloud"]
        }
    }

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .accounts: AccountListView()
        case .categories: CategorySettingsView()
        case .profiles: ProfilesView()
        case .child: ChildModeSettings()
        case .addons: AddonsView()
        case .playback: LiveSettingsView()
        case .clock: ClockSettingsPage()
        case .subtitles: SubtitleSettingsView()
        case .titles: TitleSettingsView()
        case .lists: ListSettingsView()
        default: personalDestination
        }
    }

    @MainActor @ViewBuilder
    private var personalDestination: some View {
        switch self {
        case .trakt: TraktView()
        case .language: LanguageView()
        case .appearance: AppearanceView()
        case .home: HomeSettingsView()
        case .tabs: TabBarSettings()
        case .icon: AppIconView()
        case .iconMenu: HomeScreenMenuSettings()
        case .notifications: NotificationSettingsView()
        case .accessibility: AccessibilitySettingsView()
        case .backup: BackupView()
        default: EmptyView()
        }
    }
}

struct ClockSettingsPage: View {
    @AppStorage(ConnectionSpot.enabledKey) private var showsConnections = false
    @AppStorage(ConnectionSpot.storageKey) private var connectionSpot = ConnectionSpot.topLeading

    var body: some View {
        Form {
            ClockWeatherSettings()
            Section {
                Toggle(tr("Bağlantı bilgisini göster"), isOn: $showsConnections)
                Picker(tr("Bağlantı bilgisi konumu"), selection: $connectionSpot) {
                    ForEach(ConnectionSpot.allCases) { Text($0.name).tag($0) }
                }
                .disabled(!showsConnections)
            } footer: {
                Text(tr("İzlerken hesabın kullanılan ve izin verilen bağlantı sayısı seçtiğin köşede durur, yarım dakikada bir yenilenir. Sunucu bildirmiyorsa görünmez."))
            }
        }
        .navigationTitle(tr("Saat ve hava durumu"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
