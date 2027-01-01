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
                                Text(AccountSync.shared.email ?? "Giriş yap").lineLimit(1)
                            } label: {
                                Label("Üyelik", systemImage: "person.crop.circle")
                            }
                        }
                    }
                }
                Section("Kaynaklar") {
                    NavigationLink { AccountListView() } label: {
                        CountLabel(
                            title: "Hesaplar", symbol: "person.2", count: count { $0 != .addon && $0 != .site },
                            hasProblem: !model.allFailureMessages.isEmpty)
                    }
                    NavigationLink { CategorySettingsView() } label: {
                        Label("Kategoriler", systemImage: "square.grid.2x2")
                    }
                    NavigationLink { ProfilesView() } label: {
                        LabeledContent { Text(Profiles.shared.active.name).lineLimit(1) } label: {
                            Label("Profiller", systemImage: "person.crop.circle")
                        }
                    }
                    NavigationLink { ChildModeSettings() } label: {
                        Label("Çocuk modu", systemImage: "figure.and.child.holdinghands")
                    }
                    NavigationLink { AddonsView() } label: {
                        CountLabel(title: "Eklentiler", symbol: "puzzlepiece.extension", count: count { $0 == .addon })
                    }
                    NavigationLink { SiteListView() } label: {
                        CountLabel(title: "Siteler", symbol: "globe", count: count { $0 == .site })
                    }
                }
                Section("İzleme") {
                    EnginePicker()
                    NavigationLink { LiveSettingsView() } label: {
                        Label("Oynatma ve Canlı TV", systemImage: "play.tv")
                    }
                    NavigationLink {
                        Form { ClockWeatherSettings() }
                            .navigationTitle("Saat ve hava durumu")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label("Saat ve hava durumu", systemImage: "cloud.sun")
                    }
                    NavigationLink { SubtitleSettingsView() } label: {
                        Label("Altyazı", systemImage: "captions.bubble")
                    }
                    NavigationLink { TitleSettingsView() } label: {
                        Label("Film bilgisi", systemImage: "film")
                    }
                    NavigationLink { HiddenWordsView() } label: {
                        Label("Silinecek kelimeler", systemImage: "text.badge.minus")
                    }
                    NavigationLink { TraktView() } label: {
                        Label("Trakt", systemImage: "checkmark.rectangle.stack")
                    }
                }
                Section("Kişiselleştirme") {
                    NavigationLink { AppearanceView() } label: {
                        Label("Görünüm", systemImage: "paintpalette")
                    }
                    NavigationLink { HomeSettingsView() } label: {
                        Label("Ana sayfa", systemImage: "house")
                    }
                    NavigationLink { HomeScreenMenuSettings() } label: {
                        Label("Simge menüsü", systemImage: "hand.tap")
                    }
                    NavigationLink { NotificationSettingsView() } label: {
                        Label("Bildirimler", systemImage: "bell")
                    }
                    NavigationLink { AccessibilitySettingsView() } label: {
                        Label("Erişilebilirlik", systemImage: "accessibility")
                    }
                }
                Section("Uygulama") {
                    NavigationLink { BackupView() } label: {
                        Label("Yedekle ve geri yükle", systemImage: "externaldrive")
                    }
                    if autoBackup.hasFailed {
                        Text("Otomatik yedek yazılamadı.").font(.footnote).foregroundStyle(.red)
                    }
                    HistoryTimers()
                    Button("İzleme geçmişini temizle", systemImage: "clock.arrow.circlepath") { asksToClear = true }
                        .confirmationDialog("İzleme geçmişi silinsin mi?", isPresented: $asksToClear, titleVisibility: .visible) {
                            Button("Temizle", role: .destructive) { model.clearHistory() }
                        } message: {
                            Text("Son izlenen kanallar, kaldığın yerler ve izlendi işaretleri silinir. Hesapların ve favorilerin kalır.")
                        }
                    NavigationLink { AboutView() } label: {
                        Label("Hakkında", systemImage: "info.circle")
                    }
                }
                ResetSection()
                if model.saveFailed {
                    Text("Değişiklikler telefona kaydedilemedi. Boş alanı kontrol et.")
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Bitti") { dismiss() } }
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
                        .accessibilityLabel("Güncellenemeyen hesap var")
                }
                if count > 0 { Text(count, format: .number) }
            }
        } label: {
            Label(title, systemImage: symbol)
        }
    }
}

/// Hesaplar ve listelerinin güncellenmesi.
/// Uygulamayı ilk kurulduğu hale döndürür.
private struct ResetSection: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false

    var body: some View {
        Section {
            Button("Her şeyi sıfırla", systemImage: "trash", role: .destructive) { asks = true }
                .confirmationDialog("Her şey silinsin mi?", isPresented: $asks, titleVisibility: .visible) {
                    Button("Her şeyi sil ve uygulamayı kapat", role: .destructive) { model.resetEverything() }
                } message: {
                    Text("Hesapların, favorilerin, izlediklerin ve bütün ayarların bu telefondan silinir, geri alınamaz. Dosyalar'daki yedeklerin kalır. Uygulama kapanır, açınca boş gelir.")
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
                            Button("Sil", systemImage: "trash", role: .destructive) { model.remove(source) }
                        }
                }
                .onMove { model.moveAccounts(from: $0, to: $1) }
                Button("Hesap ekle", systemImage: "plus") { showsAddSource = true }
            } footer: {
                Text("Bütün hesapların kanalları aynı kategorilerde birleşir. Parolan yalnızca bu telefonda saklanır ve sadece kendi sunucuna gönderilir. Düzenlemek için hesaba dokun, silmek için sola kaydır. Sıralamak için basılı tutup sürükle: Canlı'da her kategoride önce üstteki hesabın kanalları gelir, aynı kanal birkaç hesaptaysa onun adı ve resmi görünür.")
            }
            if model.liveAccounts.count > 1 {
                NavigationLink { AccountCompareView() } label: {
                    Label(AccountCompareView.title, systemImage: "chart.bar.xaxis")
                }
            }
            Section {
                Toggle("Hesap girişinde kategori sor", isOn: $asksCategories)
            } footer: {
                Text("Hesap eklenince kategoriler sayfası açılır, istemediklerini hemen gizlersin.")
            }
            UpdateSection()
        }
        .navigationTitle("Hesaplar")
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
                        Button("Sil", systemImage: "trash", role: .destructive) { model.remove(source) }
                    }
                }
                Button("Site ekle", systemImage: "globe") { showsAddSite = true }
            } header: {
                Text("Siteler")
            } footer: {
                Text("Film ve dizi sitelerinin kategorileri ve listeleri çekilir, Film ve Dizi sekmelerine eklenir.")
            }
        }
        .navigationTitle("Siteler")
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
                LabeledContent("Geliştiren", value: "01cay")
                LabeledContent("Sürüm", value: Self.version)
            }
            Section("Kaynaklar ve lisanslar") {
                // TMDB'nin istediği açıklama, sözcükleri değiştirilmez.
                Text("This product uses the TMDB API but is not endorsed or certified by TMDB.").font(.footnote)
                Link("Film bilgisi: TMDB", destination: URL(string: "https://www.themoviedb.org/")!)
                Link("Platform simgeleri: App Store", destination: URL(string: "https://www.apple.com/app-store/")!)
                Link("Hava: Open-Meteo (CC BY 4.0)", destination: URL(string: "https://open-meteo.com/")!)
                Link("Fırtınalar: GDACS", destination: URL(string: "https://www.gdacs.org/")!)
                Link("Hava: MET Norway (CC BY 4.0)", destination: URL(string: "https://www.met.no/en")!)
                Link("Hava: OpenWeather", destination: URL(string: "https://openweathermap.org/")!)
                Link("Hava: WeatherAPI.com", destination: URL(string: "https://www.weatherapi.com/")!)
                Link("Hava: Pirate Weather", destination: URL(string: "https://pirateweather.net/")!)
                Link("Hava: Tomorrow.io", destination: URL(string: "https://www.tomorrow.io/")!)
                Link("Hava: Visual Crossing", destination: URL(string: "https://www.visualcrossing.com/")!)
                Link("Hava: Weatherbit", destination: URL(string: "https://www.weatherbit.io/")!)
                Link("Hava ölçümleri: NOAA Aviation Weather Center", destination: URL(string: "https://aviationweather.gov/")!)
                Link("Ay görüntüleri: NASA", destination: URL(string: "https://science.nasa.gov/svs/")!)
                Link("KSPlayer (GPL 3)", destination: URL(string: "https://github.com/kingslay/KSPlayer")!)
                Link("FFmpeg (GPL 3)", destination: URL(string: "https://github.com/kingslay/FFmpegKit")!)
                Link("AetherEngine (LGPL 3)", destination: URL(string: "https://github.com/superuser404notfound/AetherEngine")!)
                Link("mpv (GPL)", destination: URL(string: "https://mpv.io/")!)
                Link("MDK (ticari olmayan kullanım)", destination: URL(string: "https://github.com/wang-bin/mdk-sdk")!)
                Link("VLCKit (LGPL 2.1)", destination: URL(string: "https://code.videolan.org/videolan/VLCKit")!)
            }
        }
        .navigationTitle("Hakkında")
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
        if showsChannels { picker("Son izlenen kanalları sil", "timer", $channelHours) }
        picker("Son izlenen filmleri sil", "film", $filmHours)
        picker("Son izlenen dizileri sil", "play.tv", $seriesHours)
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
        if hours == RecentChannels.off { return "Kapalı" }
        return hours < 24 ? "\(hours) saat sonra" : "\(hours / 24) gün sonra"
    }
}

/// Aynı süreler, geçmişin göründüğü yerlerdeki saat düğmesinde.
struct HistoryTimerMenu: View {
    var body: some View {
        Menu {
            HistoryTimers(showsChannels: false)
        } label: {
            Label("Silme süresi", systemImage: "timer").labelStyle(.iconOnly)
        }
        // Uygulamanın anahtar biçimi menüde satırları ikiye böler, silik ve dokunulmaz yapar.
        .toggleStyle(.automatic)
    }
}
