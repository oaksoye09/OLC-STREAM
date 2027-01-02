import AVFoundation
import MediaPlayer
import StreamCore
import UIKit

extension RadioStation {
    private static let accountPrefix = "iptv:"

    /// Hesaptaki radyo. Adresinde hesap bilgisi olabilir: kaydedilmez, widget'a ve radyo listesine bildirilmez.
    init(_ channel: MediaItem, url: URL, category: String) {
        self.init(id: Self.accountPrefix + channel.id, name: channel.name, url: url, logo: channel.artworkURL, country: "", tags: category)
    }

    var isFromAccount: Bool { id.hasPrefix(Self.accountPrefix) }

    /// Xtream hesabının ham yayını. Parça parça gelen (m3u8) yayının ilk parçası saniyeler sürebilir, bu hemen akar.
    fileprivate var rawURL: URL? {
        guard isFromAccount, url.pathExtension == "m3u8", url.pathComponents.contains("live") else { return nil }
        return url.deletingPathExtension().appendingPathExtension("ts")
    }

    /// Uygulamanın dışına verilebilecek hâli.
    var shareable: RadioStation {
        guard isFromAccount, let blank = URL(string: "about:blank") else { return self }
        return RadioStation(id: id, name: name, url: blank, logo: logo, country: country, tags: nil)
    }
}

/// Radyo, ekrandan çıkınca ve telefon kilitliyken de çalmayı sürdürür.
@MainActor
@Observable
final class RadioPlayer {
    enum Phase {
        case stopped
        case opening
        case playing
        case failed
    }

    static let favoritesKey = "favoriRadyolar"
    private static let recentsKey = "sonRadyolar"
    /// Seçilen radyo, Radyo sekmesinden çıkınca da çalsın.
    static let everywhereKey = "radyoHerSekmede"
    /// Widget'taki düğme de aynı oynatıcıyı kullanır.
    static let shared = RadioPlayer(directory: RadioDirectory(http: URLSessionFetcher()))

    private(set) var station: RadioStation?
    private(set) var phase = Phase.stopped
    /// Duraklatılmış radyo ekranda kalır ama ses vermez.
    var isOn: Bool { phase == .playing || phase == .opening }
    /// Radyo gönderiyorsa o an çalan şarkı.
    private(set) var song: RadioSong?
    private(set) var favorites: [RadioStation]
    /// Seçerek dinlenen son radyolar. Hesaptaki radyolar saklanmaz, adreslerinde hesabın parolası vardır.
    private(set) var recents: [RadioStation] = RadioPlayer.saved(RadioPlayer.recentsKey)
    /// Radyolar sırayla kısa kısa çalınıyor.
    private(set) var isScanning = false
    /// Radyo sekmesinin başındaki kartlar değiştikçe radyo da değişiyor.
    private(set) var isTouring = false
    /// Kullanıcı bir radyo seçti, durdurdu veya birinde kaldı. Kartlar artık radyoyu değiştirmez.
    private(set) var isHeld = false
    /// Kullanıcı kartların sesini her istediğinde artar.
    private(set) var tourRequests = 0
    /// Hoparlör düğmesiyle susturulan, kullanıcının seçtiği radyo. Ses açılınca kartların radyosu değil, yine o çalar.
    @ObservationIgnored private var silenced: (station: RadioStation, list: [RadioStation])?
    /// Geçişler sürerken bu radyoda kalınıyor.
    private(set) var isPinned = false
    @ObservationIgnored private var scanning: Task<Void, Never>?
    @ObservationIgnored private var skipsStation = false
    /// Gezilen radyolar ve sıradaki yer. Widget'tan çalarken değiştirilebilir.
    @ObservationIgnored private var scanOrder: [RadioStation] = []
    @ObservationIgnored private var scanIndex = 0
    @ObservationIgnored private(set) var scanSeconds: Double?
    /// Widget'ta "Otomatik" seçiliyse her radyonun rastgele süresi, yoksa boş. Widget sıradakileri bilsin diye önceden belirlenir.
    @ObservationIgnored private var randomPaces: [Double] = []
    private func randomPace(at index: Int) -> Double? { randomPaces.isEmpty ? nil : randomPaces[index % randomPaces.count] }
    /// Widget'ta "Şarkı bitince" seçili: süreye bakılmaz, çalan şarkı bitince sıradaki radyoya geçilir.
    @ObservationIgnored private var endsWithSong = false
    /// Çalan radyonun geçişe kadar kalan süresi.
    @ObservationIgnored private var secondsLeft = 0.0
    /// Kendiliğinden geçerken sıradaki radyolar ve yaklaşık başlama saatleri.
    var upcoming: [(station: RadioStation, start: Date)] {
        // Şarkının ne zaman biteceği bilinmez.
        guard isScanning, !isPinned, !endsWithSong, scanOrder.count > 1, let scanSeconds else { return [] }
        var wait = secondsLeft
        return (1...min(12, scanOrder.count - 1)).map { step in
            let index = (scanIndex + step) % scanOrder.count
            let start = Date.now.addingTimeInterval(max(1, wait))
            wait += (randomPace(at: index) ?? scanSeconds) + 1
            return (scanOrder[index].shareable, start)
        }
    }
    /// Widget'ın gezdirdiği radyolar, karıştırılmamış sırayla.
    @ObservationIgnored private var tourStations: [RadioStation] = []
    @ObservationIgnored private var isTourShuffled = false
    @ObservationIgnored private var lockCards = CardSection.radio
    @ObservationIgnored private var tourList: String?
    /// Çalan radyo widget'ın listesindense o liste.
    var playingList: String? {
        guard let station, !isTouring, !isLockTour, tourStations.contains(where: { $0.id == station.id }) else { return nil }
        return tourList
    }
    /// Hesaplardaki radyolar, uygulama açılırken bağlanır.
    @ObservationIgnored var accountStations: (@MainActor () async -> [RadioStation])?
    /// Gezerken geri düğmesine basıldıysa -1.
    @ObservationIgnored private var scanStep = 1
    /// Tek radyolu widget'ın başlattığı radyo.
    @ObservationIgnored private(set) var widgetStation: String?
    /// Kartlar ekran kilitliyken veya uygulama arka plandayken sesle sürüyor.
    @ObservationIgnored private(set) var isLockTour = false
    @ObservationIgnored private var lockTracks: [LockTrack] = []
    @ObservationIgnored private var lockSection = LockSection.radio
    @ObservationIgnored private var lockIndex = 0
    @ObservationIgnored private var lockStep = 1
    /// Kartlar değişince susan radyo ve sustuğu an.
    @ObservationIgnored private var lastTour: (station: RadioStation, leftAt: Date)?
    @ObservationIgnored private var heldBeforeLock = false
    @ObservationIgnored private let directory: RadioDirectory
    @ObservationIgnored private let player = AVPlayer()
    /// Kilit ekranındaki ve widget'taki ileri ve geri düğmelerinin gezdiği liste.
    @ObservationIgnored private var list: [RadioStation] = []
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var playerObservation: NSKeyValueObservation?
    @ObservationIgnored private var songReader: SongReader?
    @ObservationIgnored private var hasCommands = false
    /// Uygulama ekranda değil. İlk geçişe kadar boştur, o zaman iPhone'a sorulur.
    @ObservationIgnored private var isAway: Bool?
    /// Çalan şarkıcının resmi (iTunes). Şarkı değişince yeniden aranır.
    private var artistArtwork: [String: URL] = [:]
    /// Çalan şarkının resmi, bulunduysa.
    var picture: URL? { song.flatMap { artistArtwork[Self.artworkKey($0.artist)] } }
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    /// Takılan yayını izleyen ve gerekince yeniden bağlanan iş. Aynı anda yalnızca biri çalışır.
    @ObservationIgnored private var recovery: Task<Void, Never>?
    /// Yeni bağlantı sırada, eskisinin durum haberleri artık önemsiz.
    @ObservationIgnored private var isReconnecting = false
    @ObservationIgnored private var attempts = 0
    /// Bu radyo açıldıktan sonra en az bir kez ses verdi.
    @ObservationIgnored private var hasPlayed = false
    @ObservationIgnored private var resumesAfterInterruption = false
    @ObservationIgnored private var vlc: VLCPlayback?
    /// Alışılmış oynatıcısında açılmayan, öbürüyle denenen hesap radyoları.
    @ObservationIgnored private var usesOther: Set<String> = []
    /// Bu açılışta iki oynatıcı da denendi.
    @ObservationIgnored private var triedBoth = false
    /// Sunucunun radyolarını en son hangi oynatıcı açtı. Sonraki radyosu doğrudan onunla başlar.
    @ObservationIgnored private var otherByHost: [String: Bool] = [:]
    /// Çalarken takılmış radyolar. Yeniden açılırken daha çok biriktirirler.
    @ObservationIgnored private var stalledStations: Set<String> = []
    @ObservationIgnored private var stallWatch: Task<Void, Never>?
    /// Radyo uygulama ekranda değilken, widget'tan açıldı. Önce iPhone'un kendi oynatıcısı denenir.
    @ObservationIgnored private var startsInBackground = false
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init(directory: RadioDirectory) {
        self.directory = directory
        favorites = Self.savedFavorites
        playerObservation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.playerChanged() }
        }
        observeInterruptions()
        observeStreamEnd()
        observeBackground()
    }

    func play(_ station: RadioStation, in list: [RadioStation]) {
        widgetStation = nil
        select(station, in: list)
    }

    private func select(_ station: RadioStation, in list: [RadioStation]) {
        // Zaten çalan radyo kesilip yeniden bağlanmaz: tek bağlantılı hesap ikinci bağlantıyı reddeder.
        if self.station?.id == station.id, isOn {
            stay()
            self.list = list
            return
        }
        stay()
        tune(to: station, in: list)
        remember(station)
        if !station.isFromAccount { Task { await directory.reportListening(to: station) } }
    }

    /// Araba radyosundaki gibi: her radyoyu biraz çalıp sıradakine geçer, `stay` ile o an çalanda kalır.
    /// `seconds` verilmezse kartların süresi kullanılır. `repeats` listenin sonunda başa döner.
    func scan(_ stations: [RadioStation], seconds: Double? = nil, repeats: Bool = false) {
        stay()
        guard !stations.isEmpty else { return }
        widgetStation = nil
        isScanning = true
        scanOrder = stations
        scanSeconds = seconds
        endsWithSong = false
        randomPaces = []
        scanning = Task { [weak self] in
            var hasSound: Bool
            repeat {
                hasSound = false
                self?.scanIndex = 0
                while true {
                    guard let self, !Task.isCancelled else { return }
                    guard scanOrder.indices.contains(scanIndex) else { break }
                    let station = scanOrder[scanIndex]
                    skipsStation = false
                    scanStep = 1
                    // İki radyo arasında ses yokken iPhone uygulamayı uyutmasın.
                    stayAwake()
                    if let pace = randomPace(at: scanIndex) { scanSeconds = pace }
                    secondsLeft = (scanSeconds ?? 10) + 1
                    // Zaten çalan radyo kesilmez.
                    if self.station?.id == station.id, isOn { list = scanOrder } else { tune(to: station, in: scanOrder) }
                    var heard = 0
                    var step = 0
                    var watch = SongWatch()
                    // Süre çalarken değişebilir, bu yüzden her adımda yeniden okunur.
                    while true {
                        var seconds = scanSeconds ?? CardDuration.seconds(in: .radio, or: 10)
                        if endsWithSong {
                            if phase == .playing, watch.isOver(song, heard: Double(heard) / 4) { break }
                            // Süre sınırını `watch` koyar. Ses bir dakika kesilirse yine geçilir.
                            seconds = Double(heard) / 4 + 60
                        }
                        let wanted = Int(seconds * 4)
                        guard heard < wanted, step < wanted + 32 else { break }
                        secondsLeft = Double(wanted - heard) / 4
                        guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
                        // Raptiye basılıyken süre işlemez.
                        while isPinned, !skipsStation, isOn {
                            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
                        }
                        if phase == .playing { heard += 1 }
                        // Açılmayan radyoda 8 saniyeden çok beklenmez.
                        if skipsStation || phase == .failed || (heard == 0 && step >= 32) { break }
                        step += 1
                    }
                    if heard > 0 { hasSound = true }
                    // İlk radyodayken geri basılırsa sonuncuya döner.
                    scanIndex = scanStep < 0 && scanIndex == 0 ? scanOrder.count - 1 : scanIndex + scanStep
                }
                // Hiçbiri açılmadıysa internet yoktur, boşuna dönülmez.
            } while repeats && hasSound
            self?.isScanning = false
            self?.allowSleep()
        }
    }

    /// Radyo gezerken "Widget'ı Düzenle"de süre veya sıra değiştirildiyse çalan radyo kesilmez, yalnızca sonrakiler değişir.
    private func update(_ tour: RadioTour) {
        setPace(of: tour)
        defer { WidgetUpdates.shared.radioChanged(self) }
        guard tour.isShuffled != isTourShuffled, let station else { return }
        isTourShuffled = tour.isShuffled
        let first = tourStations.firstIndex { $0.id == station.id }
        let rest = first.map { Array(tourStations[($0 + 1)...] + tourStations[..<$0]) } ?? tourStations
        let order = [station] + (tour.isShuffled ? rest.shuffled() : rest)
        (scanOrder, scanIndex, list) = (order, 0, order)
    }

    /// O an çalan radyoda kalır.
    func stay() {
        endScan()
        isHeld = true
    }

    /// Kartına dokunulan radyo. Kart tam değişirken dokunulduysa duyulan, yani bir önceki radyo istenmiştir.
    func choose(_ station: RadioStation, in list: [RadioStation]) {
        silenced = nil
        if isTouring, self.station?.id == station.id, let lastTour, lastTour.leftAt.timeIntervalSinceNow > -1 {
            return play(lastTour.station, in: list)
        }
        play(station, in: list)
    }

    /// Öne gelen kartın radyosunu çalar.
    func tour(_ station: RadioStation, in list: [RadioStation]) {
        if isLockTour {
            endLockTour()
            // Arka planda süren radyo kesilmez, kartlar ona gider.
            if isTouring { return }
        }
        guard !isHeld else { return }
        if self.station?.id == station.id, isOn {
            self.list = list
        } else {
            if isTouring, phase == .playing, let previous = self.station { lastTour = (previous, .now) }
            endScan()
            tune(to: station, in: list)
        }
        isTouring = true
    }

    /// Çalan radyo yokken sayfaya veya başka bölüme gelinince kartlar yeniden sesli gezer.
    func releaseIfIdle() {
        if !isOn { isHeld = false }
    }

    /// Kartların hoparlörü kapatıldı.
    func silence() {
        silenced = isHeld && isOn ? station.map { ($0, list) } : nil
        stop()
    }

    /// Kartların hoparlörü açıldı.
    func unsilence() {
        guard let last = silenced else { return resumeTour() }
        silenced = nil
        play(last.station, in: last.list)
    }

    func resumeTour() {
        isHeld = false
        tourRequests += 1
    }

    /// Sekmeden çıkınca kartların açtığı radyo susar, kullanıcının seçtiği çalmayı sürdürür.
    func leaveTour() {
        if isTouring { stop() }
    }

    /// Kartlarda "şarkı bitince" seçiliyken beklenir. İptal edilirse `false`.
    func waitForSongEnd() async -> Bool {
        var watch = SongWatch()
        var heard = 0.0
        while phase != .playing || !watch.isOver(song, heard: heard) {
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return false }
            if phase == .playing { heard += 0.25 }
        }
        return true
    }

    // MARK: - Uyku zamanlayıcısı

    /// Seçilen süre, dakika. Kapalıyken sıfırdır.
    private(set) var sleepMinutes = 0
    /// Radyonun kapanacağı saat.
    private(set) var sleepsAt: Date?
    @ObservationIgnored private var sleeping: Task<Void, Never>?
    /// Widget'taki son seçim.
    @ObservationIgnored private var widgetSleep = 0
    static let sleepChoices = [15, 30, 45, 60, 120, 180, 240, 300, 480]

    /// Süre dolunca radyo kapanır. Sıfır zamanlayıcıyı kapatır.
    func setSleep(minutes: Int) {
        sleeping?.cancel()
        sleepMinutes = max(0, minutes)
        guard minutes > 0 else {
            sleepsAt = nil
            return
        }
        sleepsAt = .now.addingTimeInterval(Double(minutes) * 60)
        sleeping = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(minutes * 60))) != nil, let self else { return }
            sleepMinutes = 0
            sleepsAt = nil
            if !isVideoSound { close() }
        }
    }

    /// Widget'tan başlatılan radyoda süre başlarken kurulur, çalarken basılan düğme süreyi uzatmaz.
    func prepareSleep(_ minutes: Int?) {
        guard !isOn || isVideoSound else { return }
        widgetSleep = minutes ?? 0
        if widgetSleep > 0 { setSleep(minutes: widgetSleep) }
    }

    // MARK: - Kilit ekranında geçiş

    /// Uygulama arka plana geçince kartların sırası yalnızca sesle sürer.
    func startLockTour(_ tour: LockTour, from id: String?) {
        guard !isLockTour, tour.isAudible, tour.section.isOn, tour.section == .radio || !isOn else { return }
        lockTracks = tour.tracks()
        guard !lockTracks.isEmpty else { return }
        isLockTour = true
        lockSection = tour.section
        lockCards = tour.durationSection
        heldBeforeLock = isHeld
        runLockTour(from: lockTracks.firstIndex { $0.id == id } ?? 0)
    }

    /// Uygulamaya dönülünce kartlar kendileri sürer.
    func endLockTour() {
        guard isLockTour else { return }
        // Kilit ekranında susturulan radyo, sayfaya dönünce kendiliğinden başlamaz.
        let staysSilent = lockSection == .radio && !isScanning
        let keepsRadio = lockSection == .radio && isScanning && isOn
        isLockTour = false
        lockTracks = []
        endScan()
        allowSleep()
        // Çalan radyo dönünce kesilip yeniden açılmaz.
        if keepsRadio {
            isTouring = true
            isHeld = heldBeforeLock
            return
        }
        stop()
        isHeld = staysSilent || heldBeforeLock
    }

    /// Arka planda çalan film, dizi veya TV kanalının sesi. Radyo sayılmaz, widget'a yazılmaz.
    var isVideoSound: Bool { isLockTour && lockSection != .radio }

    /// Widget'tan radyo istenince arka plandaki kart sırası bırakılır, uygulamaya dönünce radyo kesilmez.
    private func dropLockTour() {
        guard isLockTour else { return }
        endScan()
        isLockTour = false
        lockTracks = []
    }

    private func runLockTour(from first: Int) {
        endScan()
        isScanning = true
        stayAwake()
        scanning = Task { [weak self] in
            var index = first
            var misses = 0
            // Kartın ön izlemesi hesabın bağlantısını bıraksın.
            if self?.isOn != true { guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return } }
            while true {
                guard let self, !Task.isCancelled, lockTracks.indices.contains(index) else { return }
                // Arka arkaya hiçbiri açılmıyorsa internet yoktur.
                guard misses < min(lockTracks.count, 15) else { break }
                lockIndex = index
                lockStep = 1
                skipsStation = false
                let track = lockTracks[index]
                stayAwake()
                let next = OffAirScreen.isKnown(track.id) ? nil : await track.station()
                guard !Task.isCancelled else { return }
                var heard = 0
                if let next {
                    // Kilitlenirken çalan radyo kesilmez.
                    if station?.id != next.id || !isOn { tune(to: next, in: [next]) }
                    // Geçiş kapalıysa yalnızca ileri ve geri düğmesiyle değişir.
                    let waitsForEnd = CardDuration.waitsForEnd(in: lockCards)
                    let endsWithSong = waitsForEnd && lockSection == .radio
                    let endsWithFilm = waitsForEnd && track.startsInside
                    var watch = SongWatch()
                    let wanted = endsWithSong || endsWithFilm || CardDuration.isOff(in: lockCards) ? 1_000_000 : Int(CardDuration.seconds(in: lockCards, or: lockSection == .radio ? 12 : 25) * 4)
                    for step in 0..<(wanted + 56) where heard < wanted {
                        guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
                        // Raptiye basılıyken süre işlemez.
                        while isPinned, !skipsStation, isOn {
                            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
                        }
                        if phase == .playing {
                            heard += 1
                            if heard == 1, track.startsInside { await seekInside() }
                            if endsWithSong, watch.isOver(song, heard: Double(heard) / 4) { break }
                            if endsWithFilm, isAtEnd { break }
                        }
                        if skipsStation || phase == .failed || (heard == 0 && step >= 56) { break }
                    }
                }
                misses = heard > 0 || skipsStation ? 0 : misses + 1
                index = (index + lockStep + lockTracks.count) % lockTracks.count
            }
            self?.isScanning = false
            self?.allowSleep()
        }
    }

    /// Çalan film veya bölüm bitmek üzere. Beklenirse yayın kesildi sanılıp baştan açılır.
    private var isAtEnd: Bool {
        if let vlc { return vlc.length > 0 && vlc.time >= vlc.length - 2 }
        guard let item = player.currentItem, item.duration.seconds.isFinite, item.duration.seconds > 0 else { return false }
        return item.currentTime().seconds >= item.duration.seconds - 2
    }

    private func seekInside() async {
        for _ in 0..<8 {
            if let vlc {
                if vlc.length > 0 { return vlc.seek(to: vlc.length * 0.15) }
            } else if let length = player.currentItem?.duration.seconds, length.isFinite, length > 0 {
                await player.seek(to: CMTime(seconds: length * 0.15, preferredTimescale: 600))
                return
            }
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
        }
    }

    private func endScan() {
        scanning?.cancel()
        scanning = nil
        isScanning = false
        isTouring = false
        isPinned = false
    }

    private func tune(to station: RadioStation, in list: [RadioStation]) {
        FloatingTour.shared.stop()
        self.list = list
        self.station = station
        isPinned = false
        if let tourList, !station.isFromAccount, tourStations.contains(where: { $0.id == station.id }) {
            UserDefaults.standard.set(station.id, forKey: Self.lastKey(tourList))
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        connectCommands()
        start(station)
    }

    /// Canlı yayın olduğu için duraklatmak bağlantıyı keser, sürdürmek yeniden bağlanır.
    func toggle() {
        guard let station else { return }
        // Kilit ekranında durdurulan sıra kaldığı yerden sürer.
        if isLockTour, !isOn { return runLockTour(from: lockIndex) }
        stay()
        if phase == .stopped || phase == .failed { start(station) } else { pause() }
    }

    // MARK: - Widget

    /// Raptiye. Radyolar geçiyorsa çalanda kalır, kalmışsa widget'ın listesi çalandan başlayıp geçer.
    func togglePin(tour: RadioTour?) async {
        if isOn, !isVideoSound, isScanning {
            isPinned.toggle()
        } else if let tour {
            await startMoving(tour)
        }
        WidgetUpdates.shared.radioChanged(self)
    }

    /// Swift 6.2.4 burada `var tour` ile çöküyor, kopya ayrı işlevde alınır.
    private func startMoving(_ tour: RadioTour) async {
        let isPlaying = isOn && !isVideoSound
        let current: String? = isPlaying ? station?.id : nil
        // Dururken basıldıysa raptiyenin widget'ta görünen hâli tersine döner.
        let pins = !isPlaying && !tour.isFixed
        let moving = Self.moving(tour)
        await start(moving, step: 0, from: current)
        if pins, isScanning, isOn { isPinned = true }
    }

    private static func moving(_ tour: RadioTour) -> RadioTour {
        var copy = tour
        copy.stays = false
        return copy
    }

    private func setPace(of tour: RadioTour) {
        endsWithSong = tour.seconds == RadioTour.untilSongEnds
        if tour.seconds == RadioTour.automatic {
            // Seçim değişmediyse süreler de değişmez.
            guard randomPaces.isEmpty else { return }
            randomPaces = (0..<97).map { _ in RadioTour.randomSeconds() }
            scanSeconds = randomPace(at: scanIndex)
        } else {
            randomPaces = []
            scanSeconds = endsWithSong ? nil : Double(max(5, tour.seconds))
        }
    }

    /// Tek radyolu widget'ın düğmesi. İleri düğmesiyle başka radyoya geçilmişse de çalanı durdurur.
    func toggleFromWidget(_ station: RadioStation) async {
        if isOn, !isVideoSound, widgetStation == station.id { return toggle() }
        // Hesaptaki radyonun adresi widget'ta yoktur.
        if station.isFromAccount {
            if self.station?.id == station.id { toggle() }
            return
        }
        if self.station?.id == station.id, isOn { return toggle() }
        if isVideoSound { stop() }
        dropLockTour()
        play(station, in: [station])
        widgetStation = station.id
        updateLockScreen()
        await waitForSound()
    }

    /// Listeli widget'ın çal/durdur düğmesi.
    func toggle(_ tour: RadioTour) async {
        // Arka planda film veya kanal sesi varken basılırsa istenen durdurmak değil, radyodur.
        if isOn, !isVideoSound { return toggle() }
        await start(tour, step: 0)
    }

    /// Radyo çalarken "Widget'ı Düzenle"de başka liste veya geçiş seçildi: hemen yeni seçimle sürer.
    func widgetChoiceChanged(to tour: RadioTour) async {
        guard isOn, !isVideoSound else { return }
        if (tour.sleep ?? 0) != widgetSleep {
            widgetSleep = tour.sleep ?? 0
            setSleep(minutes: widgetSleep)
        }
        if tour.list == tourList, let station, tourStations.contains(where: { $0.id == station.id }), isScanning != tour.isFixed {
            if isScanning { update(tour) }
            return
        }
        await start(tour, step: 0)
    }

    /// Önceki veya sonraki radyo. Radyo çalmıyorsa widget'ın seçiminden başlatır.
    func skip(_ step: Int, tour: RadioTour?, station chosen: RadioStation?) async {
        if isOn, !isVideoSound {
            if let tour {
                // Widget'ın listesi veya geçiş seçimi değiştiyse yeni seçimle sürer.
                if tour.list != tourList || isScanning == tour.isFixed { return await start(tour, step: step) }
                if isScanning { update(tour) }
            }
            if isScanning {
                // Süre beklenmeden geçilir, gezme sürer.
                scanStep = step
                skipsStation = true
                let old = station?.id
                for _ in 0..<8 where station?.id == old {
                    guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                }
                return
            }
            if list.count > 1 { move(step) } else if let station { await play(step, from: station) }
            return await waitForSound()
        }
        if let tour { return await start(tour, step: step) }
        guard let from = chosen ?? station else { return }
        if isVideoSound { stop() }
        dropLockTour()
        await play(step, from: from)
        widgetStation = chosen?.id
        updateLockScreen()
        await waitForSound()
    }

    /// Tek başına açılan radyonun önü ve arkası, ülkesinin çok dinlenenleridir.
    private func play(_ step: Int, from station: RadioStation) async {
        var stations = (try? await directory.stations(in: station.country.isEmpty ? "TR" : station.country)) ?? []
        if !stations.contains(where: { $0.id == station.id }) { stations.insert(station, at: 0) }
        guard stations.count > 1, let index = stations.firstIndex(where: { $0.id == station.id }) else { return }
        select(stations[(index + step + stations.count) % stations.count], in: stations)
    }

    private func stations(of tour: RadioTour) async -> [RadioStation] {
        let found: [RadioStation]? =
            switch tour.list {
            case RadioTour.favorites: favorites
            case RadioTour.account: await accountStations?()
            case RadioTour.allWorld:
                // Rastgele gelenlerin arasında Türk radyoları da bulunsun.
                if let world = try? await directory.anywhere() {
                    world + ((try? await directory.stations(in: "TR")) ?? []).prefix(100).filter { !world.contains($0) }
                } else {
                    nil
                }
            case RadioTour.allTurkey: try? await directory.stations(in: "TR")
            case RadioTour.turkey: try? await directory.stations(in: "TR")
            case RadioTour.world: try? await directory.worldwide(perCountry: 3)
            default:
                if let country = RadioTour.country(of: tour.list) {
                    try? await directory.stations(in: country)
                } else if let mix = RadioTour.mix(of: tour.list) {
                    try? await directory.stations(of: mix)
                } else if let genre = RadioGenre(rawValue: tour.list) {
                    try? await directory.stations(of: genre)
                } else {
                    nil
                }
            }
        // Liste alınamazsa favoriler çalınır.
        let stations = found.flatMap { $0.isEmpty ? nil : $0 } ?? favorites
        return tour.isWhole ? stations : Array(stations.prefix(200))
    }

    private static func lastKey(_ list: String) -> String { "widgetRadyosu-\(list)" }

    /// Listede en son çalan radyodan başlar, ilk kez açılıyorsa birincisinden.
    private func start(_ tour: RadioTour, step: Int, from playing: String? = nil) async {
        if isVideoSound { stop() }
        dropLockTour()
        // Liste hazırlanırken iPhone uygulamayı uyutmasın.
        stayAwake()
        let last = UserDefaults.standard.string(forKey: Self.lastKey(tour.list))
        let stations = await stations(of: tour)
        guard !stations.isEmpty else { return allowSleep() }
        tourStations = stations
        tourList = tour.list
        isTourShuffled = tour.isShuffled
        var order = tour.isShuffled ? stations.shuffled() : stations
        if let index = order.firstIndex(where: { $0.id == playing }) ?? order.firstIndex(where: { $0.id == last }) { order = Array(order[index...] + order[..<index]) }
        if step != 0 {
            let first = (step + order.count) % order.count
            order = Array(order[first...] + order[..<first])
        }
        guard tour.isFixed else {
            scan(order, repeats: true)
            setPace(of: tour)
            return await waitForSound()
        }
        // Radyo kendiliğinden değişmez. Yalnızca hiç açılmayanın yerine sıradaki denenir.
        for station in order.prefix(4) {
            play(station, in: order)
            await waitForSound()
            guard self.station?.id == station.id, isOn || phase == .failed else { return }
            if phase == .playing { return }
        }
    }

    /// iPhone, düğmenin işi bitince uygulamayı uyutabilir: ses gelene kadar beklenir.
    private func waitForSound() async {
        // Hesap radyosunda iki oynatıcı da denenir.
        for _ in 0..<(station?.isFromAccount == true ? 48 : 32) where phase != .playing && phase != .failed || isScanning && phase == .failed {
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
        }
    }

    /// Radyoyu kullanıcı kapatır.
    func close() {
        // Önce tutulur, yoksa kartlar aynı anda yeni radyo açabilir.
        isHeld = true
        stop()
        player.pause()
    }

    /// Başka bir video açılınca çağrılır.
    func stop() {
        guard station != nil else { return }
        let wasHeld = isHeld
        pause()
        isHeld = wasHeld
        station = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        setCommandsEnabled(false)
    }

    func isFavorite(_ station: RadioStation) -> Bool {
        favorites.contains { $0.id == station.id }
    }

    func toggleFavorite(_ station: RadioStation) {
        if isFavorite(station) { favorites.removeAll { $0.id == station.id } } else { favorites.append(station) }
        UserDefaults.standard.set(try? JSONEncoder().encode(favorites), forKey: Self.favoritesKey)
    }

    /// Yedek geri yüklendikten sonra kayıtlı listeyi okur.
    func reloadFavorites() {
        favorites = Self.savedFavorites
    }

    private func remember(_ station: RadioStation) {
        guard !station.isFromAccount else { return }
        recents = Array(([station] + recents.filter { $0.id != station.id }).prefix(10))
        UserDefaults.standard.set(try? JSONEncoder().encode(recents), forKey: Self.recentsKey)
    }

    private static var savedFavorites: [RadioStation] { saved(favoritesKey) }

    private static func saved(_ key: String) -> [RadioStation] {
        UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode([RadioStation].self, from: $0) } ?? []
    }

    private func start(_ station: RadioStation) {
        attempts = 0
        hasPlayed = false
        triedBoth = false
        resumesAfterInterruption = false
        let isInBackground = UIApplication.shared.applicationState == .background
        if isInBackground != startsInBackground {
            startsInBackground = isInBackground
            usesOther.removeAll()
            otherByHost.removeAll()
        }
        if station.isFromAccount, let host = station.url.host, let other = otherByHost[host] {
            if other { usesOther.insert(station.id) } else { usesOther.remove(station.id) }
        }
        open(station)
    }

    /// Hesap radyosu ses verdi: aynı sunucunun öteki radyoları da bu oynatıcıyla başlar.
    private func rememberPlayer() {
        guard let station, station.isFromAccount, let host = station.url.host else { return }
        otherByHost[host] = usesOther.contains(station.id)
    }

    private func open(_ station: RadioStation) {
        isReconnecting = false
        phase = .opening
        song = nil
        closeVLC()
        // Ham yayını iPhone'un oynatıcısı açamaz, VLC açar. Açılmazsa sıra ötekine gelir.
        if (station.rawURL != nil && !startsInBackground) != usesOther.contains(station.id) { return openInVLC(station) }
        let item = station.isFromAccount ? StreamIdentity.item(url: station.url) : AVPlayerItem(url: station.url)
        // Açılışta küçük tampon yeter, ses gelince büyür.
        if station.isFromAccount { item.preferredForwardBufferDuration = stalledStations.contains(station.id) ? 6 : 1 }
        let reader = SongReader { [weak self] text in
            guard let self, self.station == station else { return }
            song = RadioSong(streamTitle: text, isTurkish: station.country == "TR")
            updateLockScreen()
            loadArtistArtwork(for: station)
        }
        songReader = reader
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(reader, queue: .main)
        item.add(output)
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let id = ObjectIdentifier(item)
            Task { @MainActor [weak self] in self?.streamEnded(id) }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        reconnect(ifSilentFor: !station.isFromAccount ? 3 : triedBoth ? 6 : startsInBackground ? 7 : 4)
        updateLockScreen()
        Task {
            if await LockScreenArtwork.loadRadio(station), self.station == station { updateLockScreen() }
        }
    }

    private func openInVLC(_ station: RadioStation) {
        player.replaceCurrentItem(with: nil)
        let caching = stalledStations.contains(station.id) ? 5000 : 1000
        let vlc = VLCPlayback(url: station.rawURL ?? station.url, opensFast: true, buffer: 0, caching: caching, isAudioOnly: true)
        self.vlc = vlc
        vlc.phaseChanged = { [weak self, weak vlc] next in
            guard let self, let vlc, self.vlc === vlc else { return }
            switch next {
            case .playing:
                phase = .playing
                hasPlayed = true
                attempts = 0
                rememberPlayer()
                allowSleep()
                recovery?.cancel()
                watchStalls(of: vlc, station)
                updateLockScreen()
            case .failed, .ended: reconnect()
            default: break
            }
        }
        vlc.play()
        // Radyo çalarken ekran kararabilir.
        UIApplication.shared.isIdleTimerDisabled = false
        recovery?.cancel()
        let limit = stalledStations.contains(station.id) ? 10 : 5
        recovery = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(limit))) != nil, let self, phase != .playing else { return }
            reconnect()
        }
        updateLockScreen()
    }

    /// VLC takıldığını haber vermez, geçen süre durunca anlaşılır.
    /// İki kez takılan ya da uzun süre susan radyo, daha çok biriktirerek yeniden açılır.
    private func watchStalls(of vlc: VLCPlayback, _ station: RadioStation) {
        stallWatch?.cancel()
        stallWatch = Task { [weak self, weak vlc] in
            var last = vlc?.time ?? 0
            var hasMoved = false
            var still = 0
            var stalls = 0
            while (try? await Task.sleep(for: .seconds(1))) != nil {
                guard let self, let vlc, self.vlc === vlc else { return }
                if vlc.time != last {
                    last = vlc.time
                    hasMoved = true
                    still = 0
                    continue
                }
                // Bazı yayınlar süre bildirmez, onlar izlenmez.
                guard hasMoved else { continue }
                still += 1
                if still == 2 { stalls += 1 }
                let isWeak = stalledStations.contains(station.id)
                guard still >= (isWeak ? 10 : 5) || (stalls >= 2 && !isWeak) else { continue }
                stalledStations.insert(station.id)
                reconnect()
                return
            }
        }
    }

    private func closeVLC() {
        stallWatch?.cancel()
        vlc?.stop()
        vlc = nil
    }

    // MARK: - Yeniden bağlanma

    private func streamEnded(_ item: ObjectIdentifier) {
        guard !isReconnecting, let current = player.currentItem, ObjectIdentifier(current) == item else { return }
        reconnect()
    }

    /// Yayın bu süre içinde ses vermezse yeniden bağlanır.
    private func reconnect(ifSilentFor seconds: Double) {
        recovery?.cancel()
        recovery = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, player.timeControlStatus != .playing else { return }
            reconnect()
        }
    }

    /// Kesilen yayını giderek uzayan aralarla yeniden açar. Hiç açılmayan radyoda daha çabuk vazgeçer.
    private func reconnect() {
        recovery?.cancel()
        guard let station else { return }
        if station.isFromAccount, !hasPlayed, !triedBoth {
            triedBoth = true
            swapPlayer(of: station)
            return open(station)
        }
        guard attempts < (hasPlayed ? 10 : station.isFromAccount ? 0 : 3) else {
            // Sonraki dokunuşta iki oynatıcı da yeniden denenir.
            if !hasPlayed, triedBoth { swapPlayer(of: station) }
            disconnect()
            phase = .failed
            updateLockScreen()
            return
        }
        let delay = min(0.5 * pow(2, Double(attempts)), 10)
        attempts += 1
        isReconnecting = true
        phase = .opening
        updateLockScreen()
        stayAwake()
        recovery = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            open(station)
        }
    }

    private func swapPlayer(of station: RadioStation) {
        if usesOther.remove(station.id) == nil { usesOther.insert(station.id) }
    }

    /// Ses kesilince iOS arka plandaki uygulamayı uyutur, yeniden bağlanmak için süre ister.
    private func stayAwake() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.allowSleep() }
        }
    }

    private func allowSleep() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// Sunucu bağlantıyı kapatınca canlı yayın "bitti" sayılır.
    private func observeStreamEnd() {
        for name in [AVPlayerItem.didPlayToEndTimeNotification, AVPlayerItem.failedToPlayToEndTimeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let id = (note.object as? AVPlayerItem).map({ ObjectIdentifier($0) }) else { return }
                MainActor.assumeIsolated { self?.streamEnded(id) }
            }
        }
    }

    /// Telefon çalınca radyo susar, görüşme bitince sürer. Kulaklık çıkarılınca susar.
    private func observeInterruptions() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) {
            [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init)
            let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init)
            let shouldResume = options?.contains(.shouldResume) == true
            MainActor.assumeIsolated { self?.interruptionChanged(type, shouldResume: shouldResume) }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) {
            [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap(AVAudioSession.RouteChangeReason.init)
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated {
                if let self, self.isOn { self.pauseForSystem() }
            }
        }
    }

    private func interruptionChanged(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began:
            guard isOn else { return }
            pauseForSystem()
            resumesAfterInterruption = true
        case .ended:
            guard resumesAfterInterruption, shouldResume, phase == .stopped, let station else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            if isLockTour { return runLockTour(from: lockIndex) }
            start(station)
        default: break
        }
    }

    /// Sesi iPhone kesti, kullanıcı değil: kartların sesi kapanmış sayılmaz.
    private func pauseForSystem() {
        let (wasHeld, wasTouring) = (isHeld, isTouring)
        pause()
        (isHeld, isTouring) = (wasHeld, wasTouring)
    }

    private func pause() {
        stay()
        disconnect()
        resumesAfterInterruption = false
        phase = .stopped
        updateLockScreen()
    }

    private func disconnect() {
        recovery?.cancel()
        isReconnecting = false
        allowSleep()
        statusObservation = nil
        songReader = nil
        song = nil
        closeVLC()
        player.replaceCurrentItem(with: nil)
    }

    private func playerChanged() {
        guard !isReconnecting, player.currentItem != nil, phase == .opening || phase == .playing else { return }
        switch player.timeControlStatus {
        case .playing:
            // Radyo değişince eski yayının "çalıyor" haberi yeni bağlantı kurulmadan gelir.
            guard player.currentItem?.status == .readyToPlay else { return }
            phase = .playing
            hasPlayed = true
            rememberPlayer()
            if station?.isFromAccount == true { player.currentItem?.preferredForwardBufferDuration = 15 }
            allowSleep()
            recovery?.cancel()
            // Bir süre sorunsuz çalan yayın takılırsa denemeler baştan sayılır.
            recovery = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                self?.attempts = 0
            }
        case .waitingToPlayAtSpecifiedRate:
            guard phase == .playing else { return }
            phase = .opening
            if let station, station.isFromAccount { stalledStations.insert(station.id) }
            stayAwake()
            reconnect(ifSilentFor: 8)
        // Durmuş kalırsa yayın kopmuştur.
        case .paused:
            stayAwake()
            reconnect(ifSilentFor: 1)
        @unknown default: break
        }
        updateLockScreen()
    }

    private func move(_ step: Int) {
        if isLockTour {
            lockStep = step
            skipsStation = true
            if !isScanning { runLockTour(from: (lockIndex + step + lockTracks.count) % max(1, lockTracks.count)) }
            return
        }
        guard let station, let index = list.firstIndex(of: station) else { return }
        select(list[(index + step + list.count) % list.count], in: list)
    }

    // MARK: - Kilit ekranı

    /// Çentikte ve kilit ekranında radyo yalnızca uygulama ekranda değilken görünür.
    private func observeBackground() {
        for (name, isAway) in [
            (UIApplication.didEnterBackgroundNotification, true), (UIApplication.willEnterForegroundNotification, false),
        ] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isAway = isAway
                    if self.station != nil { self.updateLockScreen() }
                }
            }
        }
    }

    private func updateLockScreen() {
        WidgetUpdates.shared.radioChanged(self)
        guard let station else { return }
        let isAway = self.isAway ?? (UIApplication.shared.applicationState == .background)
        setCommandsEnabled(isAway)
        guard isAway else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        // Kilit ekranı: şarkıcı, şarkı adı ve radyonun adı ayrı ayrı görünür.
        let artist = song.flatMap { $0.artist.isEmpty ? nil : $0.artist }
        let title = song?.title ?? station.name
        var values: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist ?? station.name,
            MPMediaItemPropertyAlbumTitle: station.name,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: phase == .playing ? 1.0 : 0.0,
        ]
        // Şarkıcının resmi varsa o görünür; yoksa radyo logosu, o da yoksa uygulama simgesi.
        let artwork = artist.flatMap { artistArtwork[Self.artworkKey($0)] } ?? station.logo
        values[MPMediaItemPropertyArtwork] = LockScreenArtwork.ready(for: artwork)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = values
    }

    private static func artworkKey(_ artist: String) -> String {
        artist.lowercased(with: Locale(identifier: "tr_TR")).trimmingCharacters(in: .whitespaces)
    }

    /// Çalan şarkının sanatçısı için iTunes'da kapak arar; bulunca çerez gibi saklar ve kilit ekranını tazeler.
    private func loadArtistArtwork(for station: RadioStation) {
        guard let song, !song.artist.isEmpty, self.station == station else { return }
        let artist = song.artist
        let title = song.title
        let key = Self.artworkKey(artist)
        if artistArtwork[key] != nil { return }
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let found = await ArtistArtwork(http: URLSessionFetcher()).artwork(for: artist, title: title)
            guard !Task.isCancelled, let self, self.station == station, let found else { return }
            self.artistArtwork[key] = found
            // Kilit ekranına inmese de widget kendi yolundan dener.
            _ = await LockScreenArtwork.load(found)
            if self.station == station { self.updateLockScreen() }
        }
    }

    private func connectCommands() {
        guard !hasCommands else { return }
        hasCommands = true
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { if $0.phase != .playing { $0.toggle() } }
        add(center.pauseCommand) { $0.pause() }
        add(center.togglePlayPauseCommand) { $0.toggle() }
        add(center.nextTrackCommand) { $0.move(1) }
        add(center.previousTrackCommand) { $0.move(-1) }
    }

    private func add(_ command: MPRemoteCommand, action: @escaping @MainActor @Sendable (RadioPlayer) -> Void) {
        command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor [weak self] in
                if let self, station != nil { action(self) }
            }
            return .success
        }
    }

    /// Video izlerken kilit ekranı düğmeleri radyoya gitmez.
    private func setCommandsEnabled(_ isEnabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        for command in [
            center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.nextTrackCommand,
            center.previousTrackCommand,
        ] { command.isEnabled = isEnabled }
    }
}

/// Çalan şarkının bittiğini, radyonun gönderdiği şarkı adının değişmesinden anlar.
private struct SongWatch {
    private var first: RadioSong?
    /// Şarkı adı göndermeyen radyo iki ile dört dakika arası çalar.
    private let unknownLength = Double(Int.random(in: 120...240))

    mutating func isOver(_ song: RadioSong?, heard: Double) -> Bool {
        // Adı hiç değişmeyen radyoda da sonsuza kadar kalınmaz.
        guard let song else { return heard >= (first == nil ? unknownLength : 7 * 60) }
        // Açılışta bir önceki şarkının adı gelebilir, ilk 10 saniyedeki değişiklik sayılmaz.
        guard let first, heard >= 10 else {
            self.first = song
            return false
        }
        return song != first || heard >= 7 * 60
    }
}

/// Yayının içinden gelen şarkı adını okur.
private final class SongReader: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    private let received: @MainActor @Sendable (String) -> Void

    init(received: @escaping @MainActor @Sendable (String) -> Void) {
        self.received = received
    }

    func metadataOutput(
        _ output: AVPlayerItemMetadataOutput, didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        let items = groups.flatMap(\.items)
        func text(_ identifier: AVMetadataIdentifier) -> String? {
            items.last { $0.identifier == identifier }?.stringValue
        }
        let song: String
        if let title = text(.icyMetadataStreamTitle) {
            song = title
        } else if let title = text(.id3MetadataTitleDescription) {
            song = [text(.id3MetadataLeadPerformer), title].compactMap(\.self).joined(separator: " - ")
        } else {
            return
        }
        Task { @MainActor [received] in received(song) }
    }
}
