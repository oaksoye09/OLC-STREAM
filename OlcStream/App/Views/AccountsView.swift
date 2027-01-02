import StreamCore
import SwiftUI

/// Ayarlar'ın ana sayfası: her konu tek satır, ayrıntısı kendi sayfasında.
struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AutoBackup.self) private var autoBackup
    @Environment(\.dismiss) private var dismiss
    @State private var asksToClear = false

    var body: some View {
        NavigationStack {
            List {
                if AccountSync.shared.isAvailable {
                    Section {
                        NavigationLink { MembershipView() } label: {
                            LabeledContent {
                                Text(AccountSync.shared.email ?? tr("Giriş yap")).lineLimit(1)
                            } label: {
                                Label(tr("Üyelik"), systemImage: "person.crop.circle")
                            }
                        }
                    }
                }
                Section(tr("Kaynaklar")) {
                    NavigationLink { AccountListView() } label: {
                        CountLabel(
                            title: tr("Hesaplar"), symbol: "person.2", count: count { $0 != .addon && $0 != .site },
                            hasProblem: !model.allFailureMessages.isEmpty)
                    }
                    NavigationLink { CategorySettingsView() } label: {
                        Label(tr("Kategoriler"), systemImage: "square.grid.2x2")
                    }
                    NavigationLink { ProfilesView() } label: {
                        LabeledContent { Text(Profiles.shared.active.name).lineLimit(1) } label: {
                            Label(tr("Profiller"), systemImage: "person.crop.circle")
                        }
                    }
                    NavigationLink { ChildModeSettings() } label: {
                        Label(tr("Çocuk modu"), systemImage: "figure.and.child.holdinghands")
                    }
                    NavigationLink { AddonsView() } label: {
                        CountLabel(title: tr("Eklentiler"), symbol: "puzzlepiece.extension", count: count { $0 == .addon })
                    }
                    NavigationLink { SiteListView() } label: {
                        CountLabel(title: tr("Siteler"), symbol: "globe", count: count { $0 == .site })
                    }
                }
                Section(tr("İzleme")) {
                    EnginePicker()
                    NavigationLink { LiveSettingsView() } label: {
                        Label(tr("Oynatma ve Canlı TV"), systemImage: "play.tv")
                    }
                    NavigationLink { ClockSettingsPage() } label: {
                        Label(tr("Saat ve hava durumu"), systemImage: "cloud.sun")
                    }
                    NavigationLink { SubtitleSettingsView() } label: {
                        Label(tr("Altyazı"), systemImage: "captions.bubble")
                    }
                    NavigationLink { TitleSettingsView() } label: {
                        Label(tr("Film bilgisi"), systemImage: "film")
                    }
                    NavigationLink { ListSettingsView() } label: {
                        Label(tr("Listeler"), systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink { TraktView() } label: {
                        Label("Trakt", systemImage: "checkmark.rectangle.stack")
                    }
                }
                Section(tr("Kişiselleştirme")) {
                    NavigationLink { LanguageView() } label: {
                        Label(tr("Dil"), systemImage: "globe")
                    }
                    NavigationLink { AppearanceView() } label: {
                        Label(tr("Görünüm"), systemImage: "paintpalette")
                    }
                    NavigationLink { HomeSettingsView() } label: {
                        Label(tr("Ana sayfa"), systemImage: "house")
                    }
                    NavigationLink { HomeScreenMenuSettings() } label: {
                        Label(tr("Simge menüsü"), systemImage: "hand.tap")
                    }
                    NavigationLink { NotificationSettingsView() } label: {
                        Label(tr("Bildirimler"), systemImage: "bell")
                    }
                    NavigationLink { AccessibilitySettingsView() } label: {
                        Label(tr("Erişilebilirlik"), systemImage: "accessibility")
                    }
                }
                Section(tr("Uygulama")) {
                    NavigationLink { BackupView() } label: {
                        Label(tr("Yedekle ve geri yükle"), systemImage: "externaldrive")
                    }
                    if autoBackup.hasFailed || PCloudBackup.shared.problem != nil {
                        Text(tr("Otomatik yedek yazılamadı.")).font(.footnote).foregroundStyle(.red)
                    }
                    HistoryTimers()
                    Button(tr("İzleme geçmişini temizle"), systemImage: "clock.arrow.circlepath") { asksToClear = true }
                        .confirmationDialog(tr("İzleme geçmişi silinsin mi?"), isPresented: $asksToClear, titleVisibility: .visible) {
                            Button(tr("Temizle"), role: .destructive) { model.clearHistory() }
                        } message: {
                            Text(tr("Son izlenen kanallar, kaldığın yerler ve izlendi işaretleri silinir. Hesapların ve favorilerin kalır."))
                        }
                    NavigationLink { AboutView() } label: {
                        Label(tr("Hakkında"), systemImage: "info.circle")
                    }
                }
                ResetSection()
                if model.saveFailed {
                    Text(tr("Değişiklikler telefona kaydedilemedi. Boş alanı kontrol et."))
                        .foregroundStyle(.red)
                }
            }
            .modifier(SettingsSearch())
            .navigationTitle(tr("Ayarlar"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Bitti")) { dismiss() } }
        }
        // Açık pencere, ana ekrandaki renk değişikliğini kendiliğinden almıyor.
        .modifier(MenuTint())
    }

    private func count(_ matches: (Source.Kind) -> Bool) -> Int {
        model.sources.count { matches($0.kind) }
    }
}

private struct CountLabel: View {
    let title: String
    let symbol: String
    let count: Int
    var hasProblem = false

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                if hasProblem {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel(tr("Güncellenemeyen hesap var"))
                }
                if count > 0 { Text(count, format: .number) }
            }
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

/// Hesaplar ve listelerinin güncellenmesi.
/// Yalnızca ayarları ya da uygulamanın tamamını ilk haline döndürür.
private struct ResetSection: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false
    @State private var asksSettings = false
    @Environment(Notifier.self) private var notifier
    @State private var isDone = false

    var body: some View {
        Section {
            Button(tr("Tüm ayarları sıfırla"), systemImage: "arrow.counterclockwise") { asksSettings = true }
                .confirmationDialog(tr("Ayarlar ilk haline dönsün mü?"), isPresented: $asksSettings, titleVisibility: .visible) {
                    Button(tr("Sıfırla"), role: .destructive) {
                        model.resetSettings()
                        Task {
                            await notifier.setEnabled(false)
                            await notifier.reload()
                        }
                        isDone = true
                    }
                } message: {
                    Text(tr("Görünüm, oynatma, bildirim, dil ve öteki ayarlar ilk kurulduğu gibi olur. Hesapların, favorilerin, izlediklerin, profillerin, kilitlerin ve anahtarların kalır."))
                }
        } footer: {
            if isDone { Text(tr("Ayarlar ilk haline döndü.")) }
        }
        Section {
            Button(tr("Her şeyi sıfırla"), systemImage: "trash", role: .destructive) { asks = true }
                .confirmationDialog(tr("Her şey silinsin mi?"), isPresented: $asks, titleVisibility: .visible) {
                    Button(tr("Her şeyi sil ve uygulamayı kapat"), role: .destructive) { model.resetEverything() }
                } message: {
                    Text(tr("Hesapların, favorilerin, izlediklerin ve bütün ayarların bu telefondan silinir, geri alınamaz. Dosyalar'daki yedeklerin kalır. Uygulama kapanır, açınca boş gelir."))
                }
        }
    }
}

struct AccountListView: View {
    @Environment(AppModel.self) private var model
    @State private var showsAddSource = false
    @AppStorage(AddSourceView.asksKey) private var asksCategories = false

    var body: some View {
        List {
            Section {
                ForEach(model.sources.filter { $0.kind != .addon && $0.kind != .site }) { source in
                    NavigationLink { AccountDetailView(id: source.id) } label: { SourceRow(source: source) }
                        .swipeActions {
                            Button(tr("Sil"), systemImage: "trash", role: .destructive) { model.remove(source) }
                        }
                }
                .onMove { model.moveAccounts(from: $0, to: $1) }
                Button(tr("Hesap ekle"), systemImage: "plus") { showsAddSource = true }
            } footer: {
                Text(tr("Bütün hesapların kanalları aynı kategorilerde birleşir. Parolan yalnızca bu telefonda saklanır ve sadece kendi sunucuna gönderilir. Düzenlemek için hesaba dokun, silmek için sola kaydır. Sıralamak için basılı tutup sürükle: Canlı'da her kategoride önce üstteki hesabın kanalları gelir, aynı kanal birkaç hesaptaysa onun adı ve resmi görünür."))
            }
            if model.liveAccounts.count > 1 {
                NavigationLink { AccountCompareView() } label: {
                    Label(AccountCompareView.title, systemImage: "chart.bar.xaxis")
                }
            }
            Section {
                Toggle(tr("Hesap girişinde kategori sor"), isOn: $asksCategories)
            } footer: {
                Text(tr("Hesap eklenince kategoriler sayfası açılır, istemediklerini hemen gizlersin."))
            }
            UpdateSection()
        }
        .navigationTitle(tr("Hesaplar"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsAddSource) { AddSourceView() }
    }
}

private struct SiteListView: View {
    @Environment(AppModel.self) private var model
    @State private var showsAddSite = false

    var body: some View {
        List {
            Section {
                ForEach(model.sources.filter { $0.kind == .site }) { source in
                    NavigationLink { AccountDetailView(id: source.id) } label: { SourceRow(source: source) }
                    .swipeActions {
                        Button(tr("Sil"), systemImage: "trash", role: .destructive) { model.remove(source) }
                    }
                }
                Button(tr("Site ekle"), systemImage: "globe") { showsAddSite = true }
            } header: {
                Text(tr("Siteler"))
            } footer: {
                Text(tr("Film ve dizi sitelerinin kategorileri ve listeleri çekilir, Film ve Dizi sekmelerine eklenir."))
            }
        }
        .navigationTitle(tr("Siteler"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsAddSite) { AddSourceView(method: .site) }
    }
}

private struct AboutView: View {
    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        List {
            Section {
                LabeledContent(tr("Geliştiren"), value: "01cay")
                LabeledContent(tr("Sürüm"), value: Self.version)
            }
            Section(tr("Kaynaklar ve lisanslar")) {
                // TMDB'nin istediği açıklama, sözcükleri değiştirilmez.
                Text("This product uses the TMDB API but is not endorsed or certified by TMDB.").font(.footnote)
                Link(tr("Film bilgisi: TMDB"), destination: URL(string: "https://www.themoviedb.org/")!)
                Link(tr("Platform simgeleri: App Store"), destination: URL(string: "https://www.apple.com/app-store/")!)
                Link(tr("Hava: Open-Meteo (CC BY 4.0)"), destination: URL(string: "https://open-meteo.com/")!)
                Link(tr("Fırtınalar: GDACS"), destination: URL(string: "https://www.gdacs.org/")!)
                Link(tr("Hava: MET Norway (CC BY 4.0)"), destination: URL(string: "https://www.met.no/en")!)
                Link(tr("Hava: OpenWeather"), destination: URL(string: "https://openweathermap.org/")!)
                Link(tr("Hava: WeatherAPI.com"), destination: URL(string: "https://www.weatherapi.com/")!)
                Link(tr("Hava: Pirate Weather"), destination: URL(string: "https://pirateweather.net/")!)
                Link(tr("Hava: Tomorrow.io"), destination: URL(string: "https://www.tomorrow.io/")!)
                Link(tr("Hava: Visual Crossing"), destination: URL(string: "https://www.visualcrossing.com/")!)
                Link(tr("Hava: Weatherbit"), destination: URL(string: "https://www.weatherbit.io/")!)
                Link(tr("Hava ölçümleri: NOAA Aviation Weather Center"), destination: URL(string: "https://aviationweather.gov/")!)
                Link(tr("Ay görüntüleri: NASA"), destination: URL(string: "https://science.nasa.gov/svs/")!)
                Link("KSPlayer (GPL 3)", destination: URL(string: "https://github.com/kingslay/KSPlayer")!)
                Link("FFmpeg (GPL 3)", destination: URL(string: "https://github.com/kingslay/FFmpegKit")!)
                Link("AetherEngine (LGPL 3)", destination: URL(string: "https://github.com/superuser404notfound/AetherEngine")!)
                Link("mpv (GPL)", destination: URL(string: "https://mpv.io/")!)
                Link(tr("MDK (ticari olmayan kullanım)"), destination: URL(string: "https://github.com/wang-bin/mdk-sdk")!)
                Link("VLCKit (LGPL 2.1)", destination: URL(string: "https://code.videolan.org/videolan/VLCKit")!)
            }
        }
        .navigationTitle(tr("Hakkında"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Son izlenenlerin kendiliğinden silinme süreleri.
struct HistoryTimers: View {
    var showsChannels = true
    @Environment(AppModel.self) private var model
    @AppStorage(AppModel.recentHoursKey) private var channelHours = RecentChannels.defaultHours
    @AppStorage(AppModel.filmHoursKey) private var filmHours = RecentChannels.off
    @AppStorage(AppModel.seriesHoursKey) private var seriesHours = RecentChannels.off

    var body: some View {
        if showsChannels { picker(tr("Son izlenen kanalları sil"), "timer", $channelHours) }
        picker(tr("Son izlenen filmleri sil"), "film", $filmHours)
        picker(tr("Son izlenen dizileri sil"), "play.tv", $seriesHours)
    }

    private func picker(_ title: String, _ symbol: String, _ hours: Binding<Int>) -> some View {
        Picker(selection: hours) {
            ForEach(RecentChannels.hourChoices, id: \.self) { Text(name(of: $0)).tag($0) }
        } label: {
            Label(title, systemImage: symbol)
        }
        .pickerStyle(.menu)
        .onChange(of: hours.wrappedValue) { model.dropOldRecents() }
    }

    private func name(of hours: Int) -> String {
        if hours == RecentChannels.off { return tr("Kapalı") }
        return hours < 24 ? tr("\(hours) saat sonra") : tr("\(hours / 24) gün sonra")
    }
}

/// Aynı süreler, geçmişin göründüğü yerlerdeki saat düğmesinde.
struct HistoryTimerMenu: View {
    var body: some View {
        Menu {
            HistoryTimers(showsChannels: false)
        } label: {
            Label(tr("Silme süresi"), systemImage: "timer").labelStyle(.iconOnly)
        }
        // Uygulamanın anahtar biçimi menüde satırları ikiye böler, silik ve dokunulmaz yapar.
        .toggleStyle(.automatic)
    }
}
