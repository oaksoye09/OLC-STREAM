import StreamCore
import SwiftUI

struct NotificationSettingsView: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        @Bindable var notifier = notifier
        List {
            Section {
                Toggle(
                    tr("Bildirimler"),
                    isOn: Binding(
                        get: { notifier.isEnabled }, set: { isOn in Task { await notifier.setEnabled(isOn) } }))
                if notifier.isDenied {
                    Link(tr("Bildirim iznini aç"), destination: URL(string: UIApplication.openSettingsURLString)!)
                }
            } footer: {
                Text(tr("Yeni içerik, listeler yenilendikçe fark edilir. Uygulama kapalıyken ne zaman bakılacağına iPhone karar verir, bu yüzden bildirim birkaç saat gecikebilir."))
            }
            if notifier.isEnabled {
                Section {
                    Toggle(tr("Yeni eklenen filmler"), isOn: $notifier.announcesFilms)
                } footer: {
                    Text(tr("Hesaplarına film eklenince tek bildirimde kaç film geldiğini ve ilk üçünün adını yazar."))
                }
                Section {
                    Toggle(tr("Dizilerin yeni bölümleri"), isOn: $notifier.announcesEpisodes)
                } footer: {
                    Text(tr("Favorilerindeki ve izlediğin dizilerin yeni bölümü çıktığı gün haber verir."))
                }
                WeatherNotices()
                Section {
                    if notifier.wishes.isEmpty {
                        Text(tr("Beklediğin bir şey yok.")).foregroundStyle(.secondary)
                    }
                    ForEach(notifier.wishes) { title in
                        Text([title.name, title.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                            .swipeActions {
                                Button(tr("Sil"), systemImage: "trash", role: .destructive) {
                                    Task { await notifier.toggleWish(title) }
                                }
                            }
                    }
                } header: {
                    Text(tr("Gelince haber ver"))
                } footer: {
                    Text(tr("Ana sayfada bir film veya dizi aç. Hesabında yoksa \"Gelince haber ver\" düğmesi çıkar."))
                }
                Section {
                    ForEach(Genre.allCases, id: \.self) { genre in
                        Toggle(
                            genre.shownValue,
                            isOn: Binding(
                                get: { notifier.genres.contains(genre) }, set: { notifier.setGenre(genre, isOn: $0) }))
                    }
                } header: {
                    Text(tr("Sevdiğin türler"))
                } footer: {
                    Text(notifier.announcesFilms ? tr("Seçtiğin türe yeni dizi eklenince haber verir. Bu türlerdeki filmler yeni film bildiriminde başta yazar.") : tr("Seçtiğin türe yeni film veya dizi eklenince haber verir."))
                }
            }
        }
        .navigationTitle(tr("Bildirimler"))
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
                        tr("Bildirimlere izin ver"),
                        isOn: Binding(
                            get: { notifier.isEnabled }, set: { isOn in Task { await notifier.setEnabled(isOn) } }))
                    if notifier.isDenied {
                        Link(tr("Bildirim iznini aç"), destination: URL(string: UIApplication.openSettingsURLString)!)
                    }
                } footer: {
                    Text(tr("Uygulamanın bütün bildirimleri kapalı. Açınca hava bildirimlerini buradan seçersin."))
                }
            }
        }
        .navigationTitle(tr("Hava bildirimleri"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WeatherNotices: View {
    @Environment(Notifier.self) private var notifier

    var body: some View {
        @Bindable var notifier = notifier
        Section {
            Toggle(tr("Yaklaşan yağmur ve kar"), isOn: $notifier.announcesRain)
            if notifier.announcesRain {
                Picker(tr("Ne zaman"), selection: $notifier.rainLead) {
                    ForEach(Notifier.RainLead.allCases) { Text($0.title).tag($0) }
                }
            }
        } footer: {
            Text(tr("Hava durumunda görünen yerde yağış beklenince uyarır ve olasılığını yazar. Gece sessiz gelir. Tahmin bazen şaşabilir."))
        }
        Section {
            Toggle(tr("Şiddetli hava uyarıları"), isOn: $notifier.announcesWarnings)
            if notifier.announcesWarnings {
                Picker(tr("Ne zaman"), selection: $notifier.warningLead) {
                    ForEach(Notifier.RainLead.allCases) { Text($0.title).tag($0) }
                }
            }
        } footer: {
            Text(tr("Dolu, fırtına, kuvvetli rüzgâr, gök gürültüsü, şiddetli yağmur, yoğun kar, buzlanma, don, aşırı sıcak ve sis beklenince haber verir. Resmî uyarı değildir, tahminden çıkarılır."))
        }
    }
}
