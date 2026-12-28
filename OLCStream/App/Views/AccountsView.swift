import StreamCore
import SwiftUI

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AutoBackup.self) private var autoBackup
    @Environment(\.dismiss) private var dismiss
    @State private var showsAddSource = false
    @State private var showsAddSite = false

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    private var addonCount: Int { model.sources.count { $0.kind == .addon } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.sources.filter { $0.kind != .addon && $0.kind != .site }) { source in
                        NavigationLink { AccountDetailView(id: source.id) } label: { SourceRow(source: source) }
                        .swipeActions {
                            Button("Sil", systemImage: "trash", role: .destructive) { model.remove(source) }
                        }
                    }
                    Button("Hesap ekle", systemImage: "plus") { showsAddSource = true }
                } header: {
                    Text("Hesaplar")
                } footer: {
                    Text("Bütün hesapların kanalları aynı kategorilerde birleşir. Parolan yalnızca bu telefonda saklanır ve sadece kendi sunucuna gönderilir. Düzenlemek için hesaba dokun, silmek için sola kaydır.")
                }
                Section {
                    NavigationLink { AddonsView() } label: {
                        LabeledContent {
                            if addonCount > 0 { Text(addonCount, format: .number) }
                        } label: {
                            Label("Eklentiler", systemImage: "puzzlepiece.extension")
                        }
                    }
                } footer: {
                    Text("Eklenti kurma, sıralama, kapatma ve silme burada.")
                }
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
                Section {
                    EnginePicker()
                    NavigationLink { LiveSettingsView() } label: {
                        Label("Oynatma ve Canlı TV", systemImage: "play.tv")
                    }
                    NavigationLink { AppearanceView() } label: {
                        Label("Görünüm", systemImage: "paintpalette")
                    }
                    NavigationLink { HomeScreenMenuSettings() } label: {
                        Label("Simge menüsü", systemImage: "hand.tap")
                    }
                    NavigationLink { NotificationSettingsView() } label: {
                        Label("Bildirimler", systemImage: "bell")
                    }
                    NavigationLink { TitleSettingsView() } label: {
                        Label("Film bilgisi", systemImage: "film")
                    }
                    NavigationLink { BackupView() } label: {
                        Label("Yedekle ve geri yükle", systemImage: "externaldrive")
                    }
                    if autoBackup.hasFailed {
                        Text("Otomatik yedek yazılamadı.").font(.footnote).foregroundStyle(.red)
                    }
                }
                UpdateSection()
                Section("Hakkında") {
                    LabeledContent("Geliştiren", value: "01cay")
                    LabeledContent("Sürüm", value: Self.version)
                    // TMDB'nin istediği açıklama, sözcükleri değiştirilmez.
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.").font(.footnote)
                    Link("Film bilgisi: TMDB", destination: URL(string: "https://www.themoviedb.org/")!)
                    Link("Hava: Open-Meteo (CC BY 4.0)", destination: URL(string: "https://open-meteo.com/")!)
                    Link("Hava: MET Norway (CC BY 4.0)", destination: URL(string: "https://www.met.no/en")!)
                    Link("Hava: OpenWeather", destination: URL(string: "https://openweathermap.org/")!)
                    Link("KSPlayer (GPL 3)", destination: URL(string: "https://github.com/kingslay/KSPlayer")!)
                    Link("FFmpeg (GPL 3)", destination: URL(string: "https://github.com/kingslay/FFmpegKit")!)
                    Link("MDK (ticari olmayan kullanım)", destination: URL(string: "https://github.com/wang-bin/mdk-sdk")!)
                    Link("VLCKit (LGPL 2.1)", destination: URL(string: "https://code.videolan.org/videolan/VLCKit")!)
                }
                if model.saveFailed {
                    Text("Değişiklikler telefona kaydedilemedi. Boş alanı kontrol et.")
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Bitti") { dismiss() } }
            .sheet(isPresented: $showsAddSource) { AddSourceView() }
            .sheet(isPresented: $showsAddSite) { AddSourceView(method: .site) }
        }
    }
}
