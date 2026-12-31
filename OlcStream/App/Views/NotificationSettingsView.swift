import StreamCore
import SwiftUI

struct NotificationSettingsView: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        @Bindable var notifier = notifier
        List {
            Section {
                Toggle(
                    "Bildirimler",
                    isOn: Binding(
                        get: { notifier.isEnabled }, set: { isOn in Task { await notifier.setEnabled(isOn) } }))
                if notifier.isDenied {
                    Link("Bildirim iznini aç", destination: URL(string: UIApplication.openSettingsURLString)!)
                }
            } footer: {
                Text("Yeni içerik, listeler yenilendikçe fark edilir. Uygulama kapalıyken ne zaman bakılacağına iPhone karar verir, bu yüzden bildirim birkaç saat gecikebilir.")
            }
            if notifier.isEnabled {
                Section {
                    Toggle("Yeni eklenen filmler", isOn: $notifier.announcesFilms)
                } footer: {
                    Text("Hesaplarına film eklenince tek bildirimde kaç film geldiğini ve ilk üçünün adını yazar.")
                }
                Section {
                    Toggle("Dizilerin yeni bölümleri", isOn: $notifier.announcesEpisodes)
                } footer: {
                    Text("Favorilerindeki ve izlediğin dizilerin yeni bölümü çıktığı gün haber verir.")
                }
                WeatherNotices()
                Section {
                    if notifier.wishes.isEmpty {
                        Text("Beklediğin bir şey yok.").foregroundStyle(.secondary)
                    }
                    ForEach(notifier.wishes) { title in
                        Text([title.name, title.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                            .swipeActions {
                                Button("Sil", systemImage: "trash", role: .destructive) {
                                    Task { await notifier.toggleWish(title) }
                                }
                            }
                    }
                } header: {
                    Text("Gelince haber ver")
                } footer: {
                    Text("Ana sayfada bir film veya dizi aç. Hesabında yoksa \"Gelince haber ver\" düğmesi çıkar.")
                }
                Section {
                    ForEach(Genre.allCases, id: \.self) { genre in
                        Toggle(
                            genre.rawValue,
                            isOn: Binding(
                                get: { notifier.genres.contains(genre) }, set: { notifier.setGenre(genre, isOn: $0) }))
                    }
                } header: {
                    Text("Sevdiğin türler")
                } footer: {
                    Text(notifier.announcesFilms ? "Seçtiğin türe yeni dizi eklenince haber verir. Bu türlerdeki filmler yeni film bildiriminde başta yazar." : "Seçtiğin türe yeni film veya dizi eklenince haber verir.")
                }
            }
        }
        .navigationTitle("Bildirimler")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Hava ayarlarındaki bildirim sayfası. Öteki bildirimler ana ayarlardadır.
struct WeatherNotificationsView: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        List {
            if notifier.isEnabled {
                WeatherNotices()
            } else {
                Section {
                    Toggle(
                        "Bildirimlere izin ver",
                        isOn: Binding(
                            get: { notifier.isEnabled }, set: { isOn in Task { await notifier.setEnabled(isOn) } }))
                    if notifier.isDenied {
                        Link("Bildirim iznini aç", destination: URL(string: UIApplication.openSettingsURLString)!)
                    }
                } footer: {
                    Text("Uygulamanın bütün bildirimleri kapalı. Açınca hava bildirimlerini buradan seçersin.")
                }
            }
        }
        .navigationTitle("Hava bildirimleri")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WeatherNotices: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        @Bindable var notifier = notifier
        Section {
            Toggle("Yaklaşan yağmur ve kar", isOn: $notifier.announcesRain)
            if notifier.announcesRain {
                Picker("Ne zaman", selection: $notifier.rainLead) {
                    ForEach(Notifier.RainLead.allCases) { Text($0.title).tag($0) }
                }
            }
        } footer: {
            Text("Hava durumunda görünen yerde yağış beklenince uyarır ve olasılığını yazar. Gece sessiz gelir. Tahmin bazen şaşabilir.")
        }
        Section {
            Toggle("Şiddetli hava uyarıları", isOn: $notifier.announcesWarnings)
            if notifier.announcesWarnings {
                Picker("Ne zaman", selection: $notifier.warningLead) {
                    ForEach(Notifier.RainLead.allCases) { Text($0.title).tag($0) }
                }
            }
        } footer: {
            Text("Dolu, fırtına, kuvvetli rüzgâr, gök gürültüsü, şiddetli yağmur, yoğun kar, buzlanma, don, aşırı sıcak ve sis beklenince haber verir. Resmî uyarı değildir, tahminden çıkarılır.")
        }
    }
}
