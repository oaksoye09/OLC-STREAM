import StreamCore
import SwiftUI

/// Oynatma kararlılığı seçimi. Hızlı açılış ve tampon ayarlarını birlikte değiştirir.
struct StabilityPicker: View {
    @AppStorage(LiveSettings.opensFast) private var opensFast = true
    @AppStorage(LiveSettings.buffer) private var buffer = 0

    var body: some View {
        Picker(selection: Binding(get: { PlaybackStability(buffer: buffer, opensFast: opensFast) }, set: { choose($0) })) {
            ForEach(PlaybackStability.allCases) { Text($0.name).tag($0) }
        } label: {
            Label(tr("Oynatma kararlılığı"), systemImage: "gauge.with.dots.needle.50percent")
        }
    }

    private func choose(_ level: PlaybackStability) {
        buffer = level.buffer
        opensFast = level == .low
    }
}

/// Kararlılığın saniyeyle seçilen hali. İkisi aynı ayarı değiştirir.
struct StartBufferPicker: View {
    @AppStorage(LiveSettings.opensFast) private var opensFast = true
    @AppStorage(LiveSettings.buffer) private var buffer = 0

    var body: some View {
        Picker(tr("Başlangıç tamponu"), selection: Binding(get: { buffer }, set: { choose($0) })) {
            Text(tr("Yok (en hızlı)")).tag(0)
            ForEach([3, 5, 10, 20, 30], id: \.self) { Text(tr("\($0) sn")).tag($0) }
        }
    }

    private func choose(_ seconds: Int) {
        buffer = seconds
        opensFast = seconds == 0
    }
}

/// Oynatıcıda görüntü biçimine dokununca açılan seçimler.
struct DecoderPickers: View {
    @AppStorage(LiveSettings.decoder) private var decoder = VideoDecoder.automatic
    @AppStorage(LiveSettings.deinterlacing) private var deinterlacing = Deinterlacing.automatic

    var body: some View {
        List {
            Section(tr("Video kod çözücü")) {
                Picker(tr("Video kod çözücü"), selection: $decoder) {
                    ForEach(VideoDecoder.allCases) { Text($0.name).tag($0) }
                }
            }
            Section {
                Picker(tr("Deinterlace filtresi"), selection: $deinterlacing) {
                    ForEach(Deinterlacing.allCases) { Text($0.name).tag($0) }
                }
            } header: {
                Text(tr("Deinterlace filtresi"))
            } footer: {
                Text(tr("Kod çözücü KSPlayer, MDK ve mpv'de, filtre KSPlayer'da geçerlidir. Değiştirip kapatınca yayın yeniden açılır."))
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

struct LiveSettingsView: View {
    @Enhancement private var enhancement
    @AppStorage(OpeningScene.enabledKey) private var showsOpening = true
    @AppStorage(VideoScreen.playsNext) private var playsNext = true
    @AppStorage(LiveSettings.opening) private var opening = LiveOpening.home
    @AppStorage(LiveSettings.startsChannel) private var startsChannel = true
    @AppStorage(LiveSettings.hidesFirstFrames) private var hidesFirstFrames = false
    @AppStorage(OnAirFilms.previewKey) private var showsPreview = true
    @AppStorage(TitlePreview.enabledKey) private var previewsTitles = true
    @AppStorage(SongMix.enabledKey) private var showsSongs = true
    @AppStorage(PreviewSound.key) private var previewsHaveSound = PreviewSound.isOnAtFirst
    @AppStorage(LiveSettings.format) private var format = LiveFormat.transportStream
    @AppStorage(LiveSettings.floating) private var floatsByItself = true
    @AppStorage(LiveSettings.decoder) private var decoder = VideoDecoder.automatic
    @AppStorage(LiveSettings.deinterlacing) private var deinterlacing = Deinterlacing.automatic

    @AppStorage(LiveSettings.skip) private var skip = LiveSettings.defaultSkip
    @AppStorage(LiveSettings.guideShift) private var guideShift = 0
    @AppStorage(LiveSettings.background) private var playsInBackground = true
    @AppStorage(RadioPlayer.everywhereKey) private var radioEverywhere = false
    @AppStorage(LandscapeStart.storageKey) private var startsLandscape = false
    @AppStorage(AudioLanguage.storageKey) private var audioLanguage = AudioLanguage.original
    @AppStorage(AudioLanguage.liveKey) private var liveLanguage = AudioLanguage.last
    @AppStorage(LiveTracks.subtitleKey) private var liveSubtitle = ""
    @AppStorage(PauseInfo.enabledKey) private var showsPauseInfo = true
    @AppStorage(LiveSettings.infoStyle) private var infoStyle = InfoBarStyle.flow
    @AppStorage(LiveSettings.guideColor) private var guideColor = GuideColor.app
    @AppStorage(LiveSettings.skipButton) private var showsSkip = true
    @AppStorage(LiveSettings.nextButton) private var showsNext = true
    @AppStorage(LiveSettings.mutedSubtitles) private var mutedSubtitles = false
    @AppStorage(LiveSettings.recap) private var showsRecap = true
    @AppStorage(LiveSettings.genres) private var showsGenres = true
    @AppStorage(LiveSettings.buttonPlace) private var buttonPlace = PlayerButtonPlace.screen
    @AppStorage(StreamIdentity.storageKey) private var userAgent = ""
    @AppStorage(NewContentNotice.enabledKey) private var showsNewContent = true

    var body: some View {
        List {
            Section {
                Toggle(tr("Yeni içerik penceresi"), isOn: $showsNewContent)
            } footer: {
                Text(tr("Uygulama açılınca, son bakışından sonra hesaplarına eklenen film ve dizileri gösterir."))
            }
            Section {
                Toggle(tr("Açılış animasyonu"), isOn: $showsOpening)
            } footer: {
                Text(tr("Penceredeki hava bulunduğun yere göre değişir. Yeni bilgi gelene kadar son bilinen hava görünür."))
            }
            Section {
                EnginePicker().labelStyle(.titleOnly)
                Picker(tr("Oynatıcı düğmeleri"), selection: $buttonPlace) {
                    ForEach(PlayerButtonPlace.allCases) { Text($0.name).tag($0) }
                }
                Toggle(tr("Jeneriği / özeti atla düğmesi"), isOn: $showsSkip)
                Toggle(tr("Sonraki bölüm düğmesi"), isOn: $showsNext)
                Toggle(tr("Önceki bölümlerde"), isOn: $showsRecap)
                Toggle(tr("Sessizde otomatik altyazı"), isOn: $mutedSubtitles)
                Toggle(tr("Sonraki bölümü otomatik aç"), isOn: $playsNext)
            } header: {
                Text(tr("Oynatıcı"))
            } footer: {
                Text(tr("Filmlerde de geçerlidir. Otomatik, sırayla AVPlayer, KSPlayer, VLC, AetherEngine, MDK ve mpv'yi dener. Ses gelip görüntü gelmezse hemen sıradakine geçer. Birini seçersen önce o denenir, görüntü vermezse yerine başkası açılır. AetherEngine, MKV gibi dosyalarda HDR, Dolby Vision ve Dolby Atmos'u korumak içindir.\n\nDüğmeler film ve dizi içindir. Ekranda: oynat/duraklat ve ileri/geri ekranın ortasında büyük. Bilgi Barında: hepsi altta küçük. AVPlayer'ın düğmelerinin yeri değişmez.\n\nJenerik ve özet düğmesi yalnızca Plex ve Jellyfin sunucunda, sunucu yerini biliyorsa çıkar. Sonraki bölüm düğmesi son kırk saniyede görünür. Önceki bölümlerde, diziye bir haftadan uzun aradan sonra dönünce bir önceki bölümün özetini kısa süre gösterir, hesabında özet varsa. Sessizde altyazı, ses sıfıra inince açılır, ses gelince kapanır."))
            }
            Section {
                EnhancementRows(plan: $enhancement)
            } header: {
                Text(PictureEnhancement.name)
            } footer: {
                Text(tr("Filmlerde de geçerlidir, oynatıcıdaki yıldız düğmesine dokununca hepsi açılıp kapanır, basılı tutunca ayarları çıkar. Renk ve keskinliğin gücü ayrı ayrı seçilir. Kare hızı ve çözünürlük AVPlayer, KSPlayer ve AetherEngine'de çalışır, iOS 26 ister ve daha çok pil harcar. Renk bütün oynatıcılarda, keskinlik VLC dışında hepsinde çalışır."))
            }
            Section {
                Toggle(tr("Kendiliğinden küçük pencere"), isOn: $floatsByItself)
            } footer: {
                Text(tr("Açıkken izlerken ana ekrana dönersen video küçük pencerede sürer. Kapalıyken yalnızca oynatıcıdaki düğmeyle açılır."))
            }
            Section {
                Toggle(tr("Ekran kilitliyken ses sürsün"), isOn: $playsInBackground)
            } footer: {
                Text(tr("Açıkken ekranı kilitlersen kanalın veya filmin sesi devam eder. Kapalıyken video durur. Sonraki açtığın videoda geçerli olur."))
            }
            Section {
                Toggle(tr("Radyo öteki sekmelerde de çalsın"), isOn: $radioEverywhere)
            } footer: {
                Text(tr("Kapalıyken Radyo sekmesinden çıkınca radyo susar. Açıkken seçtiğin radyo sürer, düğmeleri sayfanın altında durur."))
            }
            Section {
                // Canlı'nın üstünde artık geçen kartlar yok.
                ForEach(LockSection.allCases.filter { $0 != .live }) { LockToggle($0.title, section: $0) }
            } header: {
                Text(tr("Otomatik geçiş kilitliyken sürsün"))
            } footer: {
                Text(tr("Açık olan bölümde kartlar geçerken ekranı kilitlersen veya başka uygulamaya geçersen, sıra yalnızca sesle sürer. Kilit ekranındaki düğmelerle durdurulur ve değiştirilir. Kartların sesi kapalıysa başlamaz. YouTube yayınlarında çalışmaz."))
            }
            Section {
                ControlTimePicker()
            } footer: {
                Text(tr("Görüntünün üstündeki kanal adı, program ve düğmeler bu süre sonra gizlenir. Ekrana dokununca hemen gelir veya gider."))
            }
            Section {
                Picker(tr("Atlama süresi"), selection: $skip) {
                    ForEach([5, 10, 15, 30, 60], id: \.self) { Text(tr("\($0) saniye")).tag($0) }
                }
                Toggle(tr("Oynatıcıyı yatay başlat"), isOn: $startsLandscape)
            } footer: {
                Text(tr("Atlama süresi VLC, KSPlayer, MDK, mpv ve AetherEngine düğmelerinde geçerlidir."))
            }
            Section {
                Picker(tr("Film ve dizi ses dili"), selection: $audioLanguage) {
                    ForEach(AudioLanguage.choices) { Text($0.name).tag($0) }
                }
                Picker(tr("Canlı TV ses dili"), selection: $liveLanguage) {
                    ForEach(AudioLanguage.liveChoices) { Text($0.name).tag($0) }
                }
                Picker(tr("Canlı TV altyazı"), selection: $liveSubtitle) {
                    Text(AudioLanguage.last.name).tag("")
                    Text(tr("Kapalı")).tag(LiveTracks.off)
                    ForEach(AudioLanguage.languages) { Text($0.name).tag($0.rawValue) }
                }
            } header: {
                Text(tr("Ses ve altyazı dili"))
            } footer: {
                Text(tr("Seçilen dil yayında yoksa yayının kendi dili çalar. Dil, ses veya altyazının adından (TR, Türkçe, Dublaj, English) tahmin edilir. Otomatik, kanal açıkken Kalite, kaynak ve oynatıcı sayfasından son seçtiğin dili arar. KSPlayer canlı yayında altyazı göstermez. Bir dizide oynatıcıdan elle seçtiğin ses o dizi için hatırlanır, iPhone'un oynatıcısı dışında. Film ve dizi altyazısının dili Ayarlar'daki Altyazı sayfasındadır."))
            }
            Section {
                Toggle(tr("Türler menüsünü göster"), isOn: $showsGenres)
            } header: {
                Text(tr("Türler"))
            } footer: {
                Text(tr("Film ve Dizi sayfalarındaki korku, komedi gibi türler. Kapalıyken yalnızca hesabının kendi kategorileri görünür."))
            }
            Section {
                Toggle(tr("Film bilgi barını göster"), isOn: $showsPauseInfo)
            } header: {
                Text(tr("Bilgi barı"))
            } footer: {
                Text(tr("Durdurunca film, bölüm veya yayının bilgisi görüntünün üstünde çıkar."))
            }
            Section {
                Stepper(value: $guideShift, in: -12...12) {
                    LabeledContent(tr("Yayın akışı saati"), value: guideShift == 0 ? tr("Olduğu gibi") : tr("\(guideShift.formatted(.number.sign(strategy: .always()))) saat"))
                }
            } footer: {
                Text(tr("Program saatleri kanalda yanlış görünüyorsa ileri veya geri al."))
            }
            CustomGuideSection()
            Section {
                TextField(tr("User-Agent (isteğe bağlı)"), text: $userAgent)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } footer: {
                Text(tr("Hesabını verenler özel bir User-Agent istediyse buraya yaz. Boşsa oynatıcının kendi adı gider. Yalnızca bir Xtream hesabı için gerekiyorsa hesabın kendi sayfasına yaz."))
            }
            Section {
                Picker(tr("Canlı TV açılışı"), selection: $opening) {
                    ForEach(LiveOpening.allCases) { Text($0.name).tag($0) }
                }
                Toggle(tr("Kanalı kendiliğinden başlat"), isOn: $startsChannel)
            } footer: {
                Text(tr("Açılış, uygulamayı bir sonraki açışında geçerli olur. Kendiliğinden başlatma açıkken Canlı'ya geçince son izlediğin kanal hemen oynar."))
            }
            Section {
                Toggle(tr("Kanal ön izlemesi"), isOn: $showsPreview)
                Toggle(tr("Film ve Dizi'de ön izleme"), isOn: $previewsTitles)
                Toggle(tr("Radyoda çalan şarkılar"), isOn: $showsSongs)
                Toggle(tr("Ön izlemelerin sesi"), isOn: $previewsHaveSound)
            } header: {
                Text(tr("Ön izleme"))
            } footer: {
                Text(tr("Kartlarda film, dizi ve ücretsiz kanallar oynar, radyolar sırayla gezilir. Mobil internet harcar ve hesabının bir bağlantısını kullanır. Kapalıyken kartlarda resim görünür. Kartlar sessiz gelir, sesi yanlarındaki hoparlörden de açabilirsin."))
            }
            Section {
                StabilityPicker().labelStyle(.titleOnly)
                StartBufferPicker()
            } header: {
                Text(tr("Tampon"))
            } footer: {
                Text(tr("Kanal açılırken seçtiğin saniye kadar yayın biriktirilir. Yayın o kadar geriden gelir ama internet dalgalanınca daha az donar. İki ayar birbirine bağlıdır. Düşük gecikmede kanallar en hızlı açılır. Yayın takılıyorsa artır: kanal daha geç açılır, Yüksek'te 10, En yüksek'te 30 saniye kadar canlının gerisinden gelir ama daha az donar. Sonraki kanalda geçerli olur."))
            }
            Section {
                Toggle(tr("Temiz kanal açılışı (Canlı TV)"), isOn: $hidesFirstFrames)
            } footer: {
                Text(tr("Açılıştaki bozuk görüntüyü gizler: ses hemen gelir, görüntü bir buçuk saniye sonra. AVPlayer dışındaki oynatıcılar içindir."))
            }
            Section {
                Picker(tr("Canlı yayın akış formatı"), selection: $format) {
                    ForEach(LiveFormat.allCases) { Text($0.name).tag($0) }
                }
            } footer: {
                Text(tr("Xtream canlı kanalları MPEG-TS (varsayılan, en hızlı açılış) ya da HLS olarak açılır. Seçtiğin açılmazsa öbürü denenir. AVPlayer her zaman HLS kullanır. M3U ve eklenti adresleri değişmez."))
            }
            Section {
                Picker(tr("Video kod çözücü"), selection: $decoder) {
                    ForEach(VideoDecoder.allCases) { Text($0.name).tag($0) }
                }
                Picker(tr("Deinterlace filtresi"), selection: $deinterlacing) {
                    ForEach(Deinterlacing.allCases) { Text($0.name).tag($0) }
                }
            } footer: {
                Text(tr("Otomatik önce donanımı dener, açılmazsa yazılıma geçer. Donanım seçiliyse MDK ve mpv yazılıma geçmez. Görüntü bozuk veya yeşil geliyorsa Yazılım'ı dene, daha çok pil harcar. KSPlayer, MDK ve mpv içindir. Deinterlace, 1080i yayınlardaki taraklanmayı giderir (KSPlayer). Yadif ve Standart, yayın 1080i olduğunu bildirmese de çalışır. Yadif 25 kareyi akıcı 50 kareye çevirir ama daha çok pil harcar. İkisi de sonraki kanalda geçerli olur."))
            }
            Section {
                NavigationLink { InfoBarStylePage() } label: {
                    LabeledContent(tr("Canlı TV bilgi barı"), value: infoStyle.name)
                }
                Picker(tr("EPG vurgu rengi"), selection: $guideColor) {
                    ForEach(GuideColor.allCases) { Text($0.name).tag($0) }
                }
            } header: {
                Text(tr("Arayüz"))
            } footer: {
                Text(tr("Canlı kanalda adın, programın ve yayının ölçülerinin nasıl görüneceği. Görüntünün üstünde kısa süre görünür, dokununca geri gelir. Renk, programın ilerleme çizgisindedir."))
            }
        }
        .navigationTitle(tr("Oynatma ve Canlı TV"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct RefreshPicker: View {
    let title: String
    @Binding var hours: Int
    var allowsManual = false

    var body: some View {
        Picker(title, selection: $hours) {
            Text(tr("Her açılışta")).tag(0)
            Text(tr("Her saat")).tag(1)
            ForEach([2, 3, 4, 6, 8, 12], id: \.self) { Text(tr("\($0) saatte bir")).tag($0) }
            Text(tr("Günde bir")).tag(24)
            if allowsManual { Text(tr("Elle")).tag(LiveSettings.manualRefresh) }
        }
    }
}

/// Listelerin ve yayın akışının yenilenme sıklığı ve elle güncelleme.
struct UpdateSection: View {
    @Environment(AppModel.self) private var model
    @AppStorage(LiveSettings.refreshHours) private var hours = LiveSettings.defaultRefreshHours
    @AppStorage(CustomGuide.hoursKey) private var guideHours = CustomGuide.defaultHours
    @State private var isUpdating = false

    var body: some View {
        Section {
            RefreshPicker(title: tr("Listeleri yenile"), hours: $hours, allowsManual: true)
            RefreshPicker(title: tr("Yayın akışını (EPG) yenile"), hours: $guideHours)
            Button {
                isUpdating = true
                Task {
                    await model.refreshGuide()
                    await model.refreshAll()
                    isUpdating = false
                }
            } label: {
                HStack {
                    Text(tr("Şimdi güncelle"))
                    Spacer()
                    if isUpdating { ProgressView() }
                }
            }
            .disabled(isUpdating || model.sources.isEmpty)
            if let date = model.lastRefresh {
                LabeledContent(tr("Son güncelleme"), value: date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale)))
            }
            if let date = model.lastGuideRefresh {
                LabeledContent(tr("Son EPG güncellemesi"), value: date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale)))
            }
            ForEach(model.allFailureMessages, id: \.self) { message in
                Label(message, systemImage: "exclamationmark.triangle").font(.footnote)
            }
        } header: {
            Text(tr("Güncelleme"))
        } footer: {
            Text(tr("Her açılışta seçeneği, arkadan öne her gelişinde de yeniler. Elle seçersen listeler yalnızca Şimdi güncelle'ye basınca ya da listeyi aşağı çekince yenilenir. Yayın akışı kanal açılınca alınır ve seçtiğin süre boyunca saklanır. Şimdi güncelle ikisini de yeniler."))
        }
    }
}
