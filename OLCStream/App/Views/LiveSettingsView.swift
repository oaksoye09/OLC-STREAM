import SwiftUI

struct LiveSettingsView: View {
    @AppStorage(OpeningScene.enabledKey) private var showsOpening = true
    @AppStorage(VideoScreen.playsNext) private var playsNext = true
    @AppStorage(LiveSettings.opening) private var opening = LiveOpening.home
    @AppStorage(LiveSettings.startsChannel) private var startsChannel = true
    @AppStorage(LiveSettings.opensFast) private var opensFast = true
    @AppStorage(LiveSettings.hidesFirstFrames) private var hidesFirstFrames = false
    @AppStorage(OnAirFilms.previewKey) private var showsPreview = true
    @AppStorage(LiveSettings.format) private var format = LiveFormat.transportStream

    var body: some View {
        List {
            Section {
                Toggle("Açılış animasyonu", isOn: $showsOpening)
            } footer: {
                Text("Penceredeki hava bulunduğun yere göre değişir. Hava bilgisi yoksa mevsime uyar.")
            }
            Section {
                EnginePicker().labelStyle(.titleOnly)
                Toggle("Sonraki bölümü otomatik aç", isOn: $playsNext)
            } header: {
                Text("Video")
            } footer: {
                Text("Filmlerde de geçerlidir. Otomatik, sırayla AVPlayer, VLC, KSPlayer ve MDK'yi dener. Birini seçersen yalnızca o kullanılır.")
            }
            ClockWeatherSettings()
            Section {
                Picker("Canlı TV açılışı", selection: $opening) {
                    ForEach(LiveOpening.allCases) { Text($0.name).tag($0) }
                }
                if opening != .home {
                    Toggle("Açılınca otomatik başlat", isOn: $startsChannel)
                }
            } footer: {
                Text("Uygulamayı bir sonraki açışında geçerli olur. Otomatik başlatma kapalıyken kanal ancak dokununca oynar.")
            }
            Section {
                Toggle("Canlı'da kanal ön izlemesi", isOn: $showsPreview)
            } footer: {
                Text("Canlı sekmesinin başındaki büyük kartta kanal sessizce oynar. Mobil internet harcar ve hesabının bir bağlantısını kullanır.")
            }
            Section {
                Toggle("Hızlı kanal açılışı", isOn: $opensFast)
            } footer: {
                Text("Kanal geçişini kısaltır. Yayın takılıyorsa kapat.")
            }
            Section {
                Toggle("Temiz kanal açılışı", isOn: $hidesFirstFrames)
            } footer: {
                Text("Açılıştaki bozuk görüntüyü gizler: ses hemen gelir, görüntü bir buçuk saniye sonra. AVPlayer dışındaki oynatıcılar içindir.")
            }
            Section {
                Picker("Yayın biçimi", selection: $format) {
                    ForEach(LiveFormat.allCases) { Text($0.name).tag($0) }
                }
            } footer: {
                Text("Xtream kanalları önce bu biçimde istenir, açılmazsa öbürü denenir. AVPlayer her zaman HLS kullanır. M3U ve eklenti adresleri değişmez.")
            }
        }
        .navigationTitle("Oynatma ve Canlı TV")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Listelerin yenilenme sıklığı ve elle güncelleme.
struct UpdateSection: View {
    @Environment(AppModel.self) private var model
    @AppStorage(LiveSettings.refreshHours) private var hours = LiveSettings.defaultRefreshHours
    @State private var isUpdating = false

    var body: some View {
        Section {
            Picker("Listeleri yenile", selection: $hours) {
                Text("Her açılışta").tag(0)
                Text("Her saat").tag(1)
                ForEach([2, 3, 6, 12], id: \.self) { Text("\($0) saatte bir").tag($0) }
                Text("Günde bir").tag(24)
            }
            Button {
                isUpdating = true
                Task {
                    await model.refreshAll()
                    isUpdating = false
                }
            } label: {
                HStack {
                    Text("Şimdi güncelle")
                    Spacer()
                    if isUpdating { ProgressView() }
                }
            }
            .disabled(isUpdating || model.sources.isEmpty)
            if let date = model.lastRefresh {
                LabeledContent("Son güncelleme", value: date.formatted(date: .omitted, time: .shortened))
            }
            ForEach(model.allFailureMessages, id: \.self) { message in
                Label(message, systemImage: "exclamationmark.triangle").font(.footnote)
            }
        } header: {
            Text("Güncelleme")
        } footer: {
            Text("Uygulama tamamen kapanıp açıldığında listeler her zaman yenilenir. Her açılışta seçeneği, arkadan öne her gelişinde de yeniler. Yayın akışı kanal açılınca alınır, izlerken yenilenir.")
        }
    }
}
