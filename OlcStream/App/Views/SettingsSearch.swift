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
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Ayarlarda ara")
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
    case appearance, home, tabs, icon, iconMenu, notifications, accessibility, backup

    var title: String {
        switch self {
        case .accounts: "Hesaplar"
        case .categories: "Kategoriler"
        case .profiles: "Profiller"
        case .child: "Çocuk modu"
        case .addons: "Eklentiler"
        case .playback: "Oynatma ve Canlı TV"
        case .clock: "Saat ve hava durumu"
        case .subtitles: "Altyazı"
        case .titles: "Film bilgisi"
        case .lists: "Listeler"
        case .trakt: "Trakt"
        case .appearance: "Görünüm"
        case .home: "Ana sayfa"
        case .tabs: "Sekme çubuğu"
        case .icon: "Uygulama simgesi"
        case .iconMenu: "Simge menüsü"
        case .notifications: "Bildirimler"
        case .accessibility: "Erişilebilirlik"
        case .backup: "Yedekle ve geri yükle"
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
            ["Hesap ekle", "Hesap sırası", "Hesap karşılaştırma", "Listeleri yenile", "Yayın akışını (EPG) yenile", "Şimdi güncelle", "Hesap girişinde kategori sor"]
        case .categories: ["Kategori gizle", "Kategori sırası"]
        case .profiles: ["Profil ekle", "Açılışta profil sor"]
        case .child: ["Ebeveyn şifresi", "Günlük süre sınırı", "Kategori kilidi"]
        case .addons: ["Eklenti ekle"]
        case .playback:
            [
                "Oynatıcı", "Oynatıcı düğmeleri", "Jeneriği / özeti atla düğmesi", "Sonraki bölüm", "Sessizde otomatik altyazı", "Küçük pencere (PiP)",
                "Ekran kilitliyken ses", "Atlama süresi", "Oynatıcıyı yatay başlat", "Ses dili", "Türler menüsü", "Film bilgi barı", "Canlı TV açılışı",
                "Kanalı kendiliğinden başlat", "Ön izleme", "Ön izlemelerin sesi", "Başlangıç tamponu (buffer)", "Oynatma kararlılığı", "Temiz kanal açılışı",
                "Canlı yayın akış formatı", "Video kod çözücü", "Deinterlace filtresi", "EPG vurgu rengi", "Açılış animasyonu", "Olc Enhance görüntü iyileştirme",
            ]
        case .clock: ["Saati göster", "Tarihi göster", "Hava durumunu göster", "İzlerken yeri", "Hava kaynağı", "Bağlantı bilgisini göster", "Bağlantı bilgisi konumu"]
        case .subtitles: ["Yazı boyutu", "Yazı rengi", "Yazı tipi", "Harf kenarı", "Konum", "Altyazıyı sesli oku", "Altyazı"]
        case .titles: ["TMDB anahtarı"]
        case .lists: ["Favorileri sırala", "Sporlar ve ligler", "Başlıkları sadeleştir", "Silinecek kelimeler"]
        case .trakt: ["Trakt hesabı", "İzleme geçmişi eşitleme"]
        case .appearance:
            ["Arayüz", "Yeni", "Klasik", "Tema", "Arka plan rengi", "Ekran tasarımı", "Ana sayfa tasarımı", "Gece modu", "Yazı stili", "Yazı boyutu", "Afiş boyutu", "Dizi bölümleri", "Menü rengi"]
        case .home: ["Sade ana sayfa", "Ana sayfa satırları", "Ana sayfaya kategori ekle", "Hesap durumu"]
        case .tabs: ["Sekme ekle", "Keşfet sekmesi", "Sekme sırası"]
        case .icon: ["Simge değişimi", "Otomatik simge"]
        case .iconMenu: ["Simgeye basılı tutunca çıkan menü"]
        case .notifications: ["Yaklaşan yağmur ve kar", "Şiddetli hava uyarıları", "Dizilerin yeni bölümleri", "Yeni eklenen filmler"]
        case .accessibility: ["VoiceOver", "Oynatıcı düğmeleri kalsın"]
        case .backup: ["Yedek al", "Otomatik yedek", "Yedekten dön"]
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
                Toggle("Bağlantı bilgisini göster", isOn: $showsConnections)
                Picker("Bağlantı bilgisi konumu", selection: $connectionSpot) {
                    ForEach(ConnectionSpot.allCases) { Text($0.name).tag($0) }
                }
                .disabled(!showsConnections)
            } footer: {
                Text("İzlerken hesabın kullanılan ve izin verilen bağlantı sayısı seçtiğin köşede durur, yarım dakikada bir yenilenir. Sunucu bildirmiyorsa görünmez.")
            }
        }
        .navigationTitle("Saat ve hava durumu")
        .navigationBarTitleDisplayMode(.inline)
    }
}
