import AVFoundation
import StreamCore
import SwiftUI

/// Sekmelerin en üstünde kendiliğinden ilerleyen büyük kartlar. Elle kaydırınca süre baştan başlar.
struct MixCarousel<Item: Identifiable, Accessory: View, Card: View>: View where Item.ID == String {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabVisible) private var isTabVisible
    @State private var centered: String?
    /// Yayın açılırken ön izleme bağlantıyı bırakır, tek bağlantılı hesaplar yoksa kanalı açamaz.
    @State private var isOpening = false
    @State private var isStopped = false
    /// Görüntüsü ya da sesi gelen kart.
    @State private var started: String?
    @State private var floating = FloatingTour.shared
    @State private var owner = UUID()
    @AppStorage(PreviewSound.key) private var hasSound = PreviewSound.isOnAtFirst
    @AppStorage(CardDurations.key) private var durations = CardDurations()
    /// Süresi hangi bölümün.
    let section: CardSection
    let title: String
    let items: [Item]
    /// Kullanıcı süre seçmediyse kartın ekranda kalacağı süre.
    let pause: Duration
    /// Kartta görüntü ya da ses açılacak mı. Seçilen süre o zaman yayın gelince başlar.
    let waitsForPlayback: Bool
    /// Son karttan sonra çağrılır. Yeni kartlar gelmezse başa dönülür.
    var finished: () -> Void = {}
    /// Durdur düğmesinin karttaki yeri: oynat simgesinin solu.
    var stopAlignment = Alignment.bottomTrailing
    var stopInsets = EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 16 + StopButton.size + 8)
    var stopped: () -> Void = {}
    /// Kullanıcı bir kartı seçti, kartlar kendiliğinden ilerlemez.
    var rests = false
    /// Kullanıcının seçtiği karttan sonra "Geçişi sürdür"e basılınca çağrılır.
    var resumed: () -> Void = {}
    /// Uygulamaya dönülünce arka planda çalan radyonun kartı. Kartlarda yoksa önce eklenir.
    var playing: () -> String? = { nil }
    /// Ekran kilitlenince sesle sürebilen bölümde verilir.
    var lockTour: LockTour?
    /// Küçük pencerede gezilecek yayınlar. Verilmezse kilit ekranındakiler geçerlidir, radyonun görüntüsü yoktur.
    var floatingTour: LockTour?
    /// "Geçişi durdur" görüntünün üstünde durur. YouTube buna izin vermez, orada kartın altındadır.
    var holdsOnCard = false
    /// Sekmeye her dönüşte sıradaki kartla başlanır, gösterilenler bir sonraki açılışta sona kalır.
    var startsFresh = false
    /// Canlı yayın gibi sonu olmayan kartlar.
    var endless: Set<String> = []
    /// Sekmeden çıkmadan önce karttaki yayın oynadı.
    @State private var hasPlayed = false
    @ViewBuilder let accessory: Accessory
    /// İkinci değer kartın ortada ve ekranda olduğunu söyler, ön izleme yalnızca onda oynar.
    @ViewBuilder let card: (Item, Bool) -> Card

    private struct Turn: Equatable {
        let centered: String?
        let isActive: Bool
        let ids: [String]
        let seconds: Int
        let rests: Bool
    }

    /// Geçiş süresi "Kapalı": yayın sürer, kartlar yalnızca elle kaydırılır.
    private var chosenSeconds: Int { durations[section] }
    private var isStaying: Bool { chosenSeconds == CardDuration.off }
    private var isHeld: Bool { isStaying || rests || (floating.owner == owner && floating.isHeld) }

    /// Uygulamadan çıkılırken ses kesilmez, yoksa iPhone arka planda yeniden başlatmaya izin vermeyebilir.
    /// Pencereye geçecek kart da kapatılmaz, iPhone onu arka plana geçerken alır.
    private var isActive: Bool {
        isTabVisible && !isOpening && !isStopped && !floating.isOn && (scenePhase != .background || floating.armedOwner == owner)
    }
    private var windowTour: LockTour? {
        guard let tour = floatingTour ?? lockTour, tour.section != .radio else { return nil }
        return LockTour(section: tour.section, cards: section, isAudible: hasSound, tracks: tour.tracks)
    }

    var body: some View {
        let ids = items.map(\.id)
        // Kartlar yenilenince ortadaki listeden çıkmış olabilir, o zaman baştaki geçerlidir.
        let current = centered.flatMap { ids.contains($0) ? $0 : nil } ?? ids.first
        // Derleyici uzun zinciri tek parça çözemez, bölünür.
        let linked = linkedToWindow(cards(current: current, ids: ids), ids: ids)
        let followed = tracked(linked, current: current, ids: ids)
        timed(followed, current: current, ids: ids)
            .onChange(of: isTabVisible) {
                // Küçük pencerede oynayan ve kullanıcının durdurduğu ya da sabitlediği kart yerinde kalır.
                guard isTabVisible, startsFresh, hasPlayed, !isHeld, !isStopped, !floating.isOn, ids.count > 1 else { return }
                hasPlayed = false
                advance(from: current, in: ids)
            }
    }

    private func cards(current: String?, ids: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 8) {
                    DurationMenu(cards: section, section: lockTour?.section)
                    if let windowTour { FloatingButton(tour: windowTour, current: current, owner: owner) }
                    accessory.glassButton()
                }
                .font(.subheadline.weight(.medium))
                .controlSize(.small)
                // Yer daralınca başlık küçülür, "Tümü" harf harf alt alta yazılmaz.
                .fixedSize()
            }
            .padding(.horizontal)
            BigCards {
                ForEach(items) { item in
                    card(item, isActive && item.id == current)
                        .overlay(alignment: stopAlignment) {
                            if item.id == current { StopButton(isStopped: $isStopped).padding(stopInsets) }
                        }
                        .overlay(alignment: .topTrailing) {
                            if holdsOnCard, item.id == current, ids.count > 1, !isStopped { holdButton(current).padding(12) }
                        }
                        .modifier(BigCardFrame())
                }
            }
            .scrollPosition(id: $centered)
            if !holdsOnCard, ids.count > 1, !isStopped { holdButton(current).frame(maxWidth: .infinity) }
        }
    }

    private func timed(_ content: some View, current: String?, ids: [String]) -> some View {
        let turn = Turn(centered: current, isActive: isActive, ids: ids, seconds: chosenSeconds, rests: rests || isStaying)
        return content
            .onReceive(NotificationCenter.default.publisher(for: .previewStarted)) { note in
                previewStarted(note.object as? String, current: current)
            }
            .onReceive(NotificationCenter.default.publisher(for: .channelPreviewFailed)) { note in
                previewFailed(note.object as? String, current: current, ids: ids)
            }
            .task(id: turn) { await waitForTurn(from: current, in: ids) }
    }

    private func tracked(_ content: some View, current: String?, ids: [String]) -> some View {
        content
            .onAppear { isOpening = false }
            .onReceive(NotificationCenter.default.publisher(for: .channelWillOpen)) { _ in isOpening = true }
            .onChange(of: ids) { old, new in itemsChanged(from: old, to: new) }
            .onChange(of: current) {
                started = nil
                floating.disarm(owner)
            }
            .onChange(of: isActive) {
                started = nil
                if !isActive { floating.disarm(owner) }
            }
            .onDisappear { floating.disarm(owner) }
            .onChange(of: scenePhase) { _, phase in phaseChanged(to: phase, current: current) }
    }

    private func linkedToWindow(_ content: some View, ids: [String]) -> some View {
        content
            .onChange(of: isStaying) {
                if floating.owner == owner { floating.setHeld(isStaying) }
            }
            .onChange(of: isStopped) {
                if isStopped { stopped() }
                if floating.owner == owner { floating.setPaused(isStopped) }
            }
            .onChange(of: floating.owner) { if floating.owner == owner { isStopped = false } }
            .onChange(of: floating.current) { _, shown in
                if floating.owner == owner, let shown, ids.contains(shown) { withAnimation { centered = shown } }
            }
            .onChange(of: windowTour?.isAudible) { _, isAudible in
                if floating.owner == owner, let isAudible { floating.setAudible(isAudible) }
            }
    }

    /// Kalınan kart yeni listede de varsa, ya da yalnızca sona kart eklendiyse yerinde durur.
    private func itemsChanged(from old: [String], to ids: [String]) {
        if let centered, ids.contains(centered), isStaying || ids.starts(with: old) { return }
        centered = ids.first
    }

    private func previewStarted(_ id: String?, current: String?) {
        guard let current, id == current else { return }
        started = current
        hasPlayed = true
        if startsFresh { SeenCards.remember(current, in: section) }
        if isActive, let windowTour { floating.arm(windowTour, id: current, owner: owner) }
    }

    /// Kapalı kanalın önünde beklenmez.
    private func previewFailed(_ id: String?, current: String?, ids: [String]) {
        guard isActive, id == current, ids.count > 1, !isStaying || started != current else { return }
        advance(from: current, in: ids)
    }

    private func waitForTurn(from current: String?, in ids: [String]) async {
        guard isActive, !rests, !isStaying, ids.count > 1 else { return }
        if waitsForPlayback {
            // Açılmayan yayının önünde 8 saniyeden çok beklenmez. "Bitince" seçiliyse geç açılan filme de süre tanınır.
            for _ in 0..<(chosenSeconds == CardDuration.untilEnd ? 200 : 80) {
                if started == current { break }
                guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            }
        }
        if chosenSeconds == CardDuration.untilEnd, waitsForPlayback {
            if section == .radio {
                guard await RadioPlayer.shared.waitForSongEnd() else { return }
                return advance(from: current, in: ids)
            }
            // Bitince `channelPreviewFailed` gelir ve geçilir.
            if started == current, !endless.contains(current ?? "") { return }
        }
        let wait: Duration = switch chosenSeconds {
        // Sessiz kartta saatlerce kalınmaz.
        case CardDuration.random where waitsForPlayback, CardDuration.untilEnd where waitsForPlayback: .seconds(RadioTour.randomSeconds())
        case 1...: .seconds(chosenSeconds)
        default: pause
        }
        guard (try? await Task.sleep(for: wait)) != nil else { return }
        advance(from: current, in: ids)
    }

    private func phaseChanged(to phase: ScenePhase, current: String?) {
        if phase == .active {
            RadioPlayer.shared.endLockTour()
            if isActive, let onAir = playing() { centered = onAir }
            // Kendiliğinden açılan pencere dönünce kapanır, kartlar kaldığı yerden sürer. Beğenilip kalınan yayın açık kalır.
            if floating.owner == owner, floating.openedItself, !floating.isHeld || isStaying { floating.stop() }
        }
        guard phase == .background, !floating.isOn, isTabVisible, !isOpening, !isStopped else { return }
        guard floating.armedOwner == owner else { return continueWithSound(from: current) }
        // Ana ekrana çıkınca pencere açılır. Ekran kilitlendiyse açılmaz, o zaman yalnızca ses sürer.
        let time = UIApplication.shared.beginBackgroundTask()
        Task {
            try? await Task.sleep(for: .seconds(1))
            if UIApplication.shared.applicationState == .background, !floating.adoptOpenWindow(owner) {
                floating.disarm(owner)
                continueWithSound(from: current)
            }
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    private func holdButton(_ current: String?) -> some View {
        Button {
            guard isHeld else {
                centered = current
                return durations.turnOff(section)
            }
            if isStaying { durations.turnOn(section) }
            if floating.owner == owner { floating.setHeld(false) }
            if rests { resumed() }
        } label: {
            Label(isHeld ? tr("Geçişi sürdür") : tr("Geçişi durdur"), systemImage: isHeld ? "forward.end.fill" : "pin.fill")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(isHeld ? AnyShapeStyle(.tint) : holdsOnCard ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 14)
        .frame(height: 38)
        .glass(in: .capsule, isInteractive: true)
        .contentShape(.capsule)
        .buttonStyle(.plain)
        .sensoryFeedback(.impact, trigger: isHeld)
        .accessibilityHint(isHeld ? tr("Kartlar yeniden kendiliğinden değişir") : tr("Yayın sürer, kartlar değişmez"))
    }

    private func continueWithSound(from current: String?) {
        if let lockTour { RadioPlayer.shared.startLockTour(lockTour, from: current) }
    }

    private func advance(from current: String?, in ids: [String]) {
        let index = ids.firstIndex { $0 == current } ?? 0
        if startsFresh, let current { SeenCards.remember(current, in: section) }
        if index + 1 == ids.count { finished() }
        withAnimation { centered = ids[(index + 1) % ids.count] }
    }
}

/// Sekmelerin başındaki kartların sesi, kartın yanındaki hoparlörle açılıp kapanır.
enum PreviewSound {
    static let key = "onIzlemeSesi"
    /// Bütün kartlar sessiz gelir, isteyen açar.
    static let isOnAtFirst = false
    /// Radyo kartları ayrıdır: film veya kanal ön izlemesini susturmak radyoyu susturmaz.
    static let radioKey = "radyoKartSesi"
    /// Kameralar da ayrıdır.
    static let cameraKey = "kameraKartSesi"

    /// Telefon sessiz moddayken de ses gelsin.
    static func activate() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    /// Kartlar kendiliğinden başlarken: iPhone'un yanıtı beklenirken ekran donmasın diye arka planda yapılır.
    static func activateQuietly(forRadio isRadio: Bool = false) async {
        await Task.detached(priority: .userInitiated) {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: isRadio ? .default : .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
        }.value
    }

    /// Başka uygulamada müzik çalıyor mu.
    static func isOtherPlaying() async -> Bool {
        await Task.detached(priority: .userInitiated) { AVAudioSession.sharedInstance().isOtherAudioPlaying }.value
    }

    /// Sekmeler hızla gezilirken geçilen her kart için oynatıcı açılmaz.
    static let settling = Duration.milliseconds(700)
}

struct PreviewSoundButton: View {
    @AppStorage private var hasSound: Bool

    init(isCamera: Bool = false) {
        _hasSound = AppStorage(
            wrappedValue: PreviewSound.isOnAtFirst, isCamera ? PreviewSound.cameraKey : PreviewSound.key)
    }

    var body: some View {
        Button(hasSound ? tr("Sesi kapat") : tr("Sesi aç"), systemImage: hasSound ? "speaker.wave.2.fill" : "speaker.slash.fill") {
            hasSound.toggle()
        }
        .labelStyle(.iconOnly)
        .glassButton(isLit: hasSound)
        .sensoryFeedback(.impact, trigger: hasSound)
    }
}

/// Kartlarda oynamış başlıklar. Uygulama yeniden açılınca hep aynı videoyla başlanmasın diye sona kalırlar.
@MainActor
enum SeenCards {
    private static let key = "gosterilenKartlar"
    private static let limit = 150

    static func remember(_ id: String, in section: CardSection) {
        var all = saved
        var ids = all[section.rawValue] ?? []
        guard ids.last != id else { return }
        ids.removeAll { $0 == id }
        all[section.rawValue] = Array((ids + [id]).suffix(limit))
        UserDefaults.standard.set(all, forKey: key)
    }

    /// Gösterilmemişler verilen sırayla başta, gösterilenler en eskisinden başlayarak sonda.
    static func last<Item: Identifiable>(_ items: [Item], in section: CardSection) -> [Item] where Item.ID == String {
        let places = Dictionary((saved[section.rawValue] ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: { $1 })
        let seen = items.filter { places[$0.id] != nil }.sorted { places[$0.id, default: 0] < places[$1.id, default: 0] }
        return items.filter { places[$0.id] == nil } + seen
    }

    /// Liste arkada yenilenince oynayan kart değişmesin diye duranların yeri korunur, yeni gelenler arkaya eklenir.
    static func arranged<Item: Identifiable>(_ items: [Item], after old: [Item]?, isShuffled: Bool, in section: CardSection) -> [Item]
    where Item.ID == String {
        let current = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = (old ?? []).compactMap { current[$0.id] }
        let keptIDs = Set(kept.map(\.id))
        let new = items.filter { !keptIDs.contains($0.id) }
        return kept + last(isShuffled ? new.shuffled() : new, in: section)
    }

    private static var saved: [String: [String]] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: [String]] ?? [:]
    }
}

/// Kartların sırasını yeniden kurmayı gerektiren değişiklikler.
struct CardsVersion: Equatable {
    let isShuffled: Bool
    let ids: [String]
}

/// Kartların sırası, bütün sekmelerde ortaktır. Kapalıyken listedeki sıra izlenir.
enum CardOrder {
    static let key = "kartlarKarisik"
}

/// Kartların ne kadar sonra sıradakine geçeceği, her bölümün kendi seçimidir.
enum CardDuration {
    /// Kartın kendi süresi kullanılır.
    static let automatic = 0
    /// Kartlar bu bölümde kendiliğinden değişmez.
    static let off = -1
    /// Her karta listedeki sürelerden rastgele biri. Radyo widget'ındakiyle aynı.
    static let random = -2
    /// Çalan şarkı, film, bölüm veya video bitince geçilir.
    static let untilEnd = -3
    static let choices = [5, 10, 20, 30, 45, 60, 120, 180, 300, 600, 1800, 2700, 3600, 7200, 10800, 14400, 18000, 28800]

    static func options(in section: CardSection) -> [Int] {
        // Kamera yayını bitmez.
        (section == .camera ? [off, random] : [off, random, untilEnd]) + choices
    }

    /// Seçim yapılmadıysa geçerli olan.
    static let standard = random

    static func title(_ seconds: Int, in section: CardSection) -> String {
        switch seconds {
        case off: tr("Kapalı")
        // Kamerada tek otomatik vardır.
        case automatic, random: section == .camera ? tr("Otomatik") : tr("Otomatik (rastgele)")
        case untilEnd:
            switch section {
            case .radio: tr("Otomatik (şarkı bitince)")
            case .movie, .discover: tr("Otomatik (film bitince)")
            case .series: tr("Otomatik (bölüm bitince)")
            default: tr("Otomatik (program bitince)")
            }
        case 3600...: tr("\(seconds / 3600) saat")
        case 60...: tr("\(seconds / 60) dakika")
        default: tr("\(seconds) saniye")
        }
    }

    /// Eskiden bütün bölümler tek süre kullanıyordu, o seçim hepsine geçer.
    static func splitOldChoice() {
        let oldKey = "kartSuresi"
        let old = UserDefaults.standard.integer(forKey: oldKey)
        guard old != 0 else { return }
        UserDefaults.standard.removeObject(forKey: oldKey)
        guard UserDefaults.standard.string(forKey: CardDurations.key) == nil else { return }
        var all = CardDurations()
        // Listeden kalkan 3 saniyeyi seçmiş olan en kısa süreyle sürer.
        for section in CardSection.allCases { all[section] = old > 0 ? max(5, old) : off }
        UserDefaults.standard.set(all.rawValue, forKey: CardDurations.key)
    }

    static func chosen(in section: CardSection) -> Int {
        (UserDefaults.standard.string(forKey: CardDurations.key).flatMap(CardDurations.init(rawValue:)) ?? CardDurations())[section]
    }

    static func isOff(in section: CardSection) -> Bool { chosen(in: section) == off }
    static func waitsForEnd(in section: CardSection) -> Bool { chosen(in: section) == untilEnd }

    /// Kullanıcı bu bölüme süre seçmediyse `standard`.
    static func seconds(in section: CardSection, or standard: Double) -> Double {
        let chosen = chosen(in: section)
        // Sonu olmayan yayında "bitince" de rastgele sürer.
        if chosen == random || chosen == untilEnd { return RadioTour.randomSeconds() }
        return chosen > 0 ? Double(chosen) : standard
    }
}

/// Geçiş süresi ayrı ayrı seçilen bölümler.
enum CardSection: String, CaseIterable {
    case home, live, movie, series, radio, discover, camera

    init(_ section: LockSection) { self = CardSection(rawValue: section.rawValue) ?? .discover }
}

/// Bölümlerin seçilen süreleri. Tek bir metin olarak saklanır.
struct CardDurations: RawRepresentable, Equatable {
    static let key = "kartSureleri"
    private var seconds: [String: Int] = [:]

    init() {}

    init?(rawValue: String) {
        for pair in rawValue.split(separator: ";") {
            let parts = pair.split(separator: "=")
            if parts.count == 2, let value = Int(parts[1]) { seconds[String(parts[0])] = value }
        }
    }

    var rawValue: String { seconds.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";") }

    subscript(section: CardSection) -> Int {
        get {
            let saved = seconds[section.rawValue] ?? CardDuration.automatic
            return saved == CardDuration.automatic ? CardDuration.standard : saved
        }
        set { seconds[section.rawValue] = newValue }
    }

    mutating func turnOff(_ section: CardSection) {
        if self[section] != CardDuration.off { seconds["once-\(section.rawValue)"] = self[section] }
        self[section] = CardDuration.off
    }

    /// Kapatılmadan önceki süreye döner.
    mutating func turnOn(_ section: CardSection) {
        self[section] = seconds["once-\(section.rawValue)"] ?? CardDuration.automatic
    }
}

/// Radyonun ne kadar sonra kapanacağı. Radyo sayfasının üstünde ve kartların saat menüsünde durur.
struct SleepMenu: View {
    @Environment(RadioPlayer.self) private var radio
    /// Üstte yalnızca ay simgesi görünür.
    var isIcon = false

    var body: some View {
        Menu {
            if let end { Text(tr("Radyo saat \(end) olunca kapanacak")) }
            Picker(tr("Uyku zamanlayıcısı"), selection: Binding(get: { radio.sleepMinutes }, set: { radio.setSleep(minutes: $0) })) {
                Text(tr("Kapalı")).tag(0)
                ForEach(RadioPlayer.sleepChoices, id: \.self) { Text(CardDuration.title($0 * 60, in: .radio)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label(isIcon ? tr("Uyku zamanlayıcısı") : tr("Uyku zamanlayıcısı: \(end ?? tr("Kapalı"))"), systemImage: end == nil ? "moon.zzz" : "moon.zzz.fill")
        }
        .toggleStyle(.automatic)
        .accessibilityValue(end ?? tr("Kapalı"))
    }

    private var end: String? { radio.sleepsAt?.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLanguage.locale)) }
}

/// Seçili süreyi gösteren saat simgeli menü. Süre seçiliyken renkli kalır.
struct DurationMenu: View {
    let cards: CardSection
    /// Verilirse menüde "arka planda sürsün" anahtarı da bulunur.
    var section: LockSection?
    @AppStorage(FloatingTour.opensItselfKey) private var opensWindow = true
    @AppStorage(CardDurations.key) private var durations = CardDurations()

    var body: some View {
        Menu {
            // Süre listesi uzun, ayrı menüde durur.
            Menu(tr("Geçiş süresi: \(CardDuration.title(durations[cards], in: cards))"), systemImage: "timer") {
                Picker(tr("Geçiş süresi"), selection: $durations[cards]) {
                    ForEach(CardDuration.options(in: cards), id: \.self) { Text(CardDuration.title($0, in: cards)).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            if cards == .radio { SleepMenu() }
            if let section {
                Section(tr("Uygulamadan çıkınca")) {
                    LockToggle(tr("Ses sürsün"), section: section)
                    if section != .radio, FloatingTour.shared.isSupported { Toggle(tr("Küçük pencere açılsın"), isOn: $opensWindow) }
                }
            }
        } label: {
            Label(tr("Geçiş süresi"), systemImage: "timer").labelStyle(.iconOnly)
        }
        // Uygulamanın anahtar biçimi (Appearance) menüye sığmaz: satır ikiye bölünür, silik kalır ve dokunulmaz.
        // Menüdeki seçim listeleri de içeride anahtardır.
        .toggleStyle(.automatic)
        .glassButton(isLit: durations[cards] != CardDuration.standard)
        .accessibilityValue(CardDuration.title(durations[cards], in: cards))
    }
}

/// Açıkken menü rengiyle dolu kalır ve kartlar karışık gelir.
struct ShuffleButton: View {
    @AppStorage private var isShuffled: Bool
    private let isLoading: Bool

    init() {
        _isShuffled = AppStorage(wrappedValue: false, CardOrder.key)
        isLoading = false
    }

    /// Radyonun sırası öteki sekmelerden ayrıdır.
    init(radioIsLoading: Bool) {
        _isShuffled = AppStorage(wrappedValue: RadioCardChoice.isShuffledAtFirst, RadioCardChoice.orderKey)
        isLoading = radioIsLoading
    }

    var body: some View {
        Button { isShuffled.toggle() } label: {
            Label(tr("Karışık"), systemImage: "shuffle")
                .labelStyle(.iconOnly)
                .symbolEffect(.bounce, value: isShuffled)
                .opacity(isLoading ? 0 : 1)
                .overlay { if isLoading { ProgressView().controlSize(.small) } }
        }
        .glassButton(isLit: isShuffled)
        .allowsHitTesting(!isLoading)
        .sensoryFeedback(.impact, trigger: isShuffled)
        .accessibilityAddTraits(isShuffled ? .isSelected : [])
    }
}

/// Ortadaki kartın yayınını ve kartların ilerlemesini durdurur, basınca kaldığı karttan sürer.
struct StopButton: View {
    static let size: CGFloat = 46
    @Binding var isStopped: Bool

    var body: some View {
        Button { isStopped.toggle() } label: {
            Image(systemName: isStopped ? "playpause.fill" : "pause.fill")
                .font(.title3)
                .foregroundStyle(isStopped ? AnyShapeStyle(.tint) : AnyShapeStyle(.white))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Self.size, height: Self.size)
                .glass(in: .circle, isInteractive: true)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact, trigger: isStopped)
        .accessibilityLabel(isStopped ? tr("Sürdür") : tr("Durdur"))
    }
}

/// Ana sayfa, Film ve Dizi'nin en üstü. Ortadakinin içinden bir bölüm oynar, süre dolunca sıradakine geçer.
struct TitleMix<Accessory: View>: View {
    @Environment(\.isTabVisible) private var isTabVisible
    @Environment(AppModel.self) private var model
    @Environment(RadioPlayer.self) private var radio
    @AppStorage(TitlePreview.enabledKey) private var showsPreview = true
    @AppStorage(PreviewSound.key) private var hasSound = PreviewSound.isOnAtFirst
    let title: String
    let items: [MediaItem]
    let section: LockSection
    @AppStorage(CardOrder.key) private var isShuffled = false
    /// Baştaki yüz yirmi başlık, daha önce gösterilenler sonda. Karışık açıkken rastgele sırayla.
    @State private var ordered: [MediaItem]?
    @State private var page = 0
    @ViewBuilder let accessory: Accessory

    var body: some View {
        let all = (ordered ?? Array(items.prefix(120))).filter { model.artworkURL(of: $0) != nil }
        let pages = max(1, (all.count + 11) / 12)
        let shown = Array(all.dropFirst(page % pages * 12).prefix(12))
        if !shown.isEmpty {
            MixCarousel(
                section: CardSection(section), title: title, items: shown, pause: .seconds(25), waitsForPlayback: showsPreview && !radio.isOn, finished: { page += 1 },
                lockTour: LockTour(section: section, isAudible: showsPreview && hasSound) { all.map { LockTrack($0, model: model) } },
                holdsOnCard: true, startsFresh: true
            ) {
                HStack(spacing: 8) {
                    if showsPreview { PreviewSoundButton() }
                    ShuffleButton()
                    accessory
                }
            } card: { item, isCentered in
                NavigationLink(value: item) {
                    TitleMixCard(item: item, isPlaying: isCentered && showsPreview && !radio.isOn)
                }
            }
            .onChange(of: isShuffled) {
                ordered = nil
                page = 0
            }
            .task(id: CardsVersion(isShuffled: isShuffled, ids: items.prefix(120).map(\.id))) {
                ordered = SeenCards.arranged(Array(items.prefix(120)), after: ordered, isShuffled: isShuffled, in: CardSection(section))
            }
            .task(id: "\(isTabVisible)-\(shown.map(\.id))") {
                guard isTabVisible, showsPreview else { return }
                for series in shown where series.kind == .series {
                    if Task.isCancelled { return }
                    _ = await FirstEpisodes.episode(of: series, model: model)
                }
            }
        }
    }
}

private struct TitleMixCard: View {
    @AppStorage(PreviewSound.key) private var hasSound = PreviewSound.isOnAtFirst
    let item: MediaItem
    let isPlaying: Bool

    var body: some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { Artwork(item: item).blur(radius: 24).opacity(0.6) }
            .overlay { Artwork(item: item).aspectRatio(2 / 3, contentMode: .fit).padding(.vertical, 10) }
            .overlay { if isPlaying { TitlePreview(item: item, hasSound: hasSound).id(item.id).allowsHitTesting(false).accessibilityHidden(true) } }
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.shownName).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        PlayingSourceLabel(item: item)
                    }
                    Spacer()
                    // Durdur düğmesinin yeri.
                    Color.clear.frame(width: StopButton.size + 8, height: 1)
                    PlayBadge()
                }
                .foregroundStyle(.white)
                .padding()
            }
            .clipped()
            .cardShape(26)
    }
}

/// Filmin veya dizinin ilk bölümünün içinden görüntü. Açılamazsa afiş görünmeye devam eder.
struct TitlePreview: View {
    static let enabledKey = "filmOnIzleme"

    @Environment(AppModel.self) private var model
    let item: MediaItem
    var hasSound = false
    /// Kendiliğinden başlayan ön izleme, başka uygulamada çalan müziği durdurmaz.
    var yieldsToMusic = true
    var onReady: () -> Void = {}
    var onFailure: () -> Void = {}
    @State private var player = AVPlayer()
    @State private var embedded: VLCPlayback?
    @State private var embeddedURL: URL?
    @State private var sound: Bool?
    @State private var reopening: Task<Void, Never>?
    /// iPhone'un oynatıcısının açamadığı sunucular, dosya türüne göre. Sonraki filmler beklemeden VLC ile başlar.
    @MainActor private static var embeddedHosts: Set<String> = []
    /// Başlıkların kalınan saniyesi. Başka sekmeden dönünce aynı bölüm baştan oynamasın diye uygulama açıkken tutulur.
    @MainActor private static var places: [String: Double] = [:]
    @State private var hasStarted = false

    var body: some View {
        ZStack {
            PreviewLayer(player: player)
            if let embedded { EmbeddedSurface(playback: embedded).opacity(embedded.time > 0 ? 1 : 0) }
        }
        .task {
            // Kaydırırken geçilen her filme bağlanılmaz.
            if yieldsToMusic {
                guard (try? await Task.sleep(for: PreviewSound.settling)) != nil else { return }
                if await PreviewSound.isOtherPlaying() { return }
            }
            if isAudible { await PreviewSound.activateQuietly() }
            if Task.isCancelled { return }
            let start = ContinuousClock.now
            for copy in copies {
                // Açılmayan başlığın önünde uzun beklenmez.
                guard start.duration(to: .now) < .seconds(12) else { break }
                if let url = await address(of: copy), !Task.isCancelled, await play(url) {
                    hasStarted = true
                    FloatingTour.shared.offer(embedded == nil ? player : nil, id: item.id)
                    NotificationCenter.default.post(name: .previewStarted, object: item.id)
                    onReady()
                    if isAudible { await reopenWithSound() }
                    return
                }
                close()
                if Task.isCancelled { return }
            }
            NotificationCenter.default.post(name: .channelPreviewFailed, object: item.id)
            onFailure()
        }
        // Uzun süre seçiliyken film biterse sıradaki karta geçilir.
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { ended in
            if let done = ended.object as? AVPlayerItem, done === player.currentItem {
                NotificationCenter.default.post(name: .channelPreviewFailed, object: item.id)
            }
        }
        .onChange(of: embedded?.phase == .ended) { _, hasEnded in
            if hasEnded { NotificationCenter.default.post(name: .channelPreviewFailed, object: item.id) }
        }
        .onChange(of: hasSound) { _, isOn in soundChanged(to: isOn) }
        .onDisappear {
            reopening?.cancel()
            close()
        }
    }

    /// Kalınan yer, yoksa jeneriği geçen bir yer.
    private func start(in length: Double) -> Double {
        if let place = Self.places[item.id], place < length * 0.95 { return place }
        return length * 0.15
    }

    private func close() {
        if hasStarted {
            hasStarted = false
            let place = embedded?.time ?? player.currentTime().seconds
            if place.isFinite, place > 0 { Self.places[item.id] = place }
        }
        // Kart küçük pencereye geçtiyse orada oynamayı sürdürür.
        if FloatingTour.shared.isUsing(player) { return }
        player.replaceCurrentItem(with: nil)
        embedded?.stop()
        embedded = nil
    }

    /// Aynı başlığın hesaplardaki karşılıkları, hesap başına bir tane. Biri açılmazsa sıradaki denenir.
    private var copies: [MediaItem] {
        var known: Set<UUID?> = []
        return ([item] + model.variants(of: item)).filter { known.insert($0.sourceID).inserted }
    }

    private func address(of copy: MediaItem) async -> URL? {
        if copy.kind == .movie { return try? await model.streams(for: .movie(copy)).first?.url }
        guard let episode = await FirstEpisodes.episode(of: copy, model: model) else { return nil }
        return try? await model.streams(for: .episode(episode, series: copy)).first?.url
    }

    /// Jenerik yerine filmin içinden bir yer gösterilir. Görüntü gelince `true` döner.
    private func play(_ url: URL) async -> Bool {
        let host = "\(url.host ?? "") \(url.pathExtension)"
        let triesSystem = !PlaybackSupport.needsEmbeddedPlayer(url) && !Self.embeddedHosts.contains(host)
        if triesSystem {
            let stream = StreamIdentity.item(url: url)
            stream.preferredPeakBitRate = isAudible ? 4_000_000 : 1_500_000
            player.isMuted = !isAudible
            player.replaceCurrentItem(with: stream)
            player.playImmediately(atRate: 1)
            if await waits(5, for: { stream.presentationSize != .zero }, orUntil: { stream.status == .failed }) {
                let length = stream.duration.seconds
                if length.isFinite, length > 0 {
                    await player.seek(to: CMTime(seconds: start(in: length), preferredTimescale: 600))
                }
                return !Task.isCancelled
            }
            // iPhone'un oynatıcısı açamadı, bağlantı bırakılınca VLC denenir.
            player.replaceCurrentItem(with: nil)
            guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return false }
        }
        let playback = VLCPlayback(url: url, opensFast: true, buffer: 0, isSilent: !isAudible, caching: 400)
        embedded = playback
        embeddedURL = url
        playback.play()
        let hasFailed = { playback.phase == .failed || playback.phase == .ended }
        guard await waits(8, for: { playback.time > 0 && playback.length > 0 }, orUntil: hasFailed) else {
            return playback.time > 0
        }
        if triesSystem { Self.embeddedHosts.insert(host) }
        playback.seek(to: start(in: playback.length))
        return true
    }

    /// Yayın açılırken düğmeye basıldıysa son istenen geçerlidir.
    private var isAudible: Bool { sound ?? hasSound }

    /// Yayın sürerken yalnızca sesi değişir. Yeniden bağlanmak, tek bağlantılı hesapta görüntüyü düşürüyordu.
    private func soundChanged(to isOn: Bool) {
        sound = isOn
        player.isMuted = !isOn
        player.currentItem?.preferredPeakBitRate = isOn ? 4_000_000 : 1_500_000
        embedded?.isMuted = !isOn
        // Yeniden açılma sürüyorsa yarıda kesilmez, son istenen ses ona da uygulanır.
        guard isOn, reopening == nil else { return }
        reopening = Task {
            await PreviewSound.activateQuietly()
            await reopenWithSound()
            reopening = nil
        }
    }

    /// VLC sessiz açıldıysa sesi sonradan gelmez: eski bağlantı bırakılır, aynı yayın sesiyle açılır.
    private func reopenWithSound() async {
        guard !Task.isCancelled, let old = embedded, old.isSilent, old.time > 0, let url = embeddedURL else { return }
        let place = old.time
        old.stop()
        embedded = nil
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        let playback = VLCPlayback(url: url, opensFast: true, buffer: 0, isSilent: false, caching: 400)
        playback.isMuted = !isAudible
        embedded = playback
        playback.play()
        let hasFailed = { playback.phase == .failed || playback.phase == .ended }
        let isOpen = await waits(10, for: { playback.time > 0 && playback.length > 0 }, orUntil: hasFailed)
        guard !Task.isCancelled else { return }
        if isOpen {
            playback.seek(to: place)
        } else {
            NotificationCenter.default.post(name: .channelPreviewFailed, object: item.id)
        }
    }

    private func waits(_ seconds: Int, for isReady: () -> Bool, orUntil hasFailed: () -> Bool) async -> Bool {
        for _ in 0..<(seconds * 10) {
            if isReady() { return true }
            guard !hasFailed(), (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return isReady()
    }
}

/// Radyolarda o an çalan şarkılar.
@MainActor
@Observable
final class SongMix {
    struct Card: Identifiable {
        var id: String { station.id }
        let station: RadioStation
        /// Radyo göndermiyorsa yoktur.
        let song: RadioSong?
        let picture: URL?
    }

    static let enabledKey = "radyoSarkilari"
    private static let size = 12

    private(set) var cards: [Card] = []
    /// Değişince sıradaki radyolara sorulur.
    private(set) var round = 0
    /// Karıştırılan kartlar henüz gelmedi.
    private(set) var isShuffling = false
    @ObservationIgnored private(set) var stations: [RadioStation] = []
    /// Karıştırılmamış sıra: favorilerde kullanıcınınki, dünyada en çok dinlenen başta.
    @ObservationIgnored private var ordered: [RadioStation] = []
    @ObservationIgnored private var isShuffled = RadioCardChoice.isShuffled
    /// Sıra değişince baştan başlanan tur.
    @ObservationIgnored private var firstRound = 0
    /// Hangi bölümün kartları olduğu. Her bölümün radyoları ayrıdır.
    enum Kind { case genres, countries, account, favorites }

    let kind: Kind
    /// Favoriler ve hesaptaki radyolar dışarıdan verilir, şarkı adı göndermeyenleri de gösterilir.
    private var hasOwnStations: Bool { kind == .favorites || kind == .account }

    /// Kullanıcının seçtiği ülke, tür veya IPTV kategorisi. Boşsa bölümün bütün radyoları gezilir.
    private(set) var list: String
    /// Yeni seçilen listenin kartları henüz gelmedi.
    private(set) var isChanging = false
    /// Seçilen listede ve kullanıcının kendi radyolarında şarkı adı göndermeyenler de gösterilir.
    private var showsAll: Bool { hasOwnStations || !list.isEmpty }

    init(_ kind: Kind) {
        self.kind = kind
        list = RadioCardChoice.list(of: kind)
    }

    func choose(_ new: String) {
        guard new != list else { return }
        list = new
        RadioCardChoice.save(new, of: kind)
        stations = []
        ordered = []
        cards = []
        isChanging = true
        round += 1
        firstRound = round
    }

    func next() { round += 1 }

    /// Arka planda sırası gelmiş radyonun kartı yoksa başa eklenir.
    func include(_ station: RadioStation) {
        guard !cards.contains(where: { $0.id == station.id }) else { return }
        cards.insert(Card(station: station, song: nil, picture: nil), at: 0)
    }

    func setShuffled(_ isOn: Bool) {
        guard isOn != isShuffled else { return }
        isShuffled = isOn
        stations = isOn ? ordered.shuffled() : ordered
        guard !stations.isEmpty else { return }
        isShuffling = true
        round += 1
        firstRound = round
    }

    private func setStations(_ all: [RadioStation]) {
        ordered = all
        stations = isShuffled ? all.shuffled() : all
    }

    private static var popular: Task<[RadioStation], Never>?

    /// Türler ve Ülkeler aynı listeyi bir kez indirir.
    private static func popularStations() async -> [RadioStation] {
        let task = popular ?? Task { (try? await RadioDirectory(http: URLSessionFetcher()).worldwide(perCountry: 12)) ?? [] }
        popular = task
        let found = await task.value
        if found.isEmpty { popular = nil }
        return found
    }

    /// Verilen radyolar ya da dünyada çok dinlenenlerin bu bölüme düşenleri.
    func loadStations(own: [RadioStation]) async {
        if hasOwnStations {
            // Seçilen kategori hesaptan kalktıysa hepsi gezilir.
            let chosen = list.isEmpty ? own : own.filter { $0.tags == list }
            let own = chosen.isEmpty ? own : chosen
            // Karıştırılmış sıra, radyolar değişmedikçe korunur.
            if Set(stations) != Set(own) { setStations(own) }
            return
        }
        guard stations.isEmpty else { return }
        let wanted = list
        if !wanted.isEmpty {
            let found = await RadioCardChoice.stations(of: wanted)
            guard !Task.isCancelled, stations.isEmpty, wanted == list else { return }
            return setStations(found)
        }
        let popular = await Self.popularStations()
        guard !Task.isCancelled, stations.isEmpty, wanted == list else { return }
        let mix = RadioMix(popular)
        setStations(kind == .genres ? mix.genres : mix.countries)
    }

    func load(own: [RadioStation] = []) async {
        defer {
            if !Task.isCancelled {
                isShuffling = false
                isChanging = false
            }
        }
        let known = !showsAll && stations.isEmpty && cards.isEmpty ? remembered : []
        if !known.isEmpty {
            // Kartlar beklemeden gelir: daha önce şarkı adı göndermiş radyolar, şarkıları geldikçe yazılır.
            let first = Array((isShuffled ? known.shuffled() : known).prefix(Self.size))
            cards = first.map { Card(station: $0, song: nil, picture: nil) }
            async let list: Void = loadStations(own: own)
            await fill(first)
            await list
            return
        }
        await loadStations(own: own)
        guard !stations.isEmpty else {
            cards = []
            return
        }
        if kind == .account {
            // Şarkı adı sorulmaz: her soru hesabın bir bağlantısını tutar. Çalan radyonun şarkısı kartta görünür.
            let pages = (stations.count + Self.size - 1) / Self.size
            cards = stations.dropFirst((round - firstRound) % pages * Self.size).prefix(Self.size)
                .map { Card(station: $0, song: nil, picture: nil) }
            return
        }
        // Şarkı adı göndermeyen radyolar çok, yeterince kart çıkana kadar birkaç grup denenir.
        var found: [Card] = []
        // Ekran boşken gelen her kart hemen gösterilir, en yavaş radyo beklenmez.
        let isEmpty = cards.isEmpty
        let groups = (stations.count + Self.size - 1) / Self.size
        for step in 0..<min(3, groups) {
            let start = ((round - firstRound) * 3 + step) % groups * Self.size
            let asked = Array(stations[start..<min(start + Self.size, stations.count)])
            if isEmpty, showsAll {
                cards += asked.map { Card(station: $0, song: nil, picture: nil) }
                await fill(asked)
                continue
            }
            var answers: [Card] = []
            await ask(asked) { card in
                guard card.song != nil || showsAll else { return }
                answers.append(card)
                if isEmpty { cards.append(card) }
            }
            guard !Task.isCancelled else { return }
            found += asked.compactMap { station in answers.first { $0.id == station.id } }
        }
        if !isEmpty, !found.isEmpty { cards = found }
        remember(found)
    }

    /// Ekrandaki kartlara şarkıları geldikçe yazar.
    private func fill(_ stations: [RadioStation]) async {
        var answers: [Card] = []
        await ask(stations) { card in
            guard card.song != nil, let index = cards.firstIndex(where: { $0.id == card.id }) else { return }
            cards[index] = card
            answers.append(card)
        }
        remember(answers)
    }

    private func ask(_ stations: [RadioStation], each: (Card) -> Void) async {
        await withTaskGroup(of: Card.self) { group in
            for station in stations {
                group.addTask { await Self.card(of: station) }
            }
            for await card in group where !Task.isCancelled { each(card) }
        }
    }

    private var rememberedKey: String { kind == .genres ? "kartRadyolari-tur" : "kartRadyolari-ulke" }

    /// Şarkı adı gönderdiği bilinen radyolar, son görülen başta.
    private var remembered: [RadioStation] {
        UserDefaults.standard.data(forKey: rememberedKey).flatMap { try? JSONDecoder().decode([RadioStation].self, from: $0) } ?? []
    }

    private func remember(_ cards: [Card]) {
        let new = cards.filter { $0.song != nil }.map(\.station)
        guard !showsAll, !new.isEmpty else { return }
        let ids = Set(new.map(\.id))
        let all = Array((new + remembered.filter { !ids.contains($0.id) }).prefix(60))
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: rememberedKey)
    }

    private nonisolated static func card(of station: RadioStation) async -> Card {
        guard let text = await IcyTitle.current(at: station.url),
            let song = RadioSong(streamTitle: text, isTurkish: station.country == "TR"), !song.artist.isEmpty
        else { return Card(station: station, song: nil, picture: nil) }
        let picture = await ArtistArtwork(http: URLSessionFetcher()).artwork(for: song.artist, title: song.title)
        return Card(station: station, song: song, picture: picture)
    }
}

struct SongCarousel: View {
    private struct Turn: Equatable {
        let isPlaying: Bool
        let requests: Int
    }

    @Environment(RadioPlayer.self) private var radio
    @AppStorage(PreviewSound.radioKey) private var hasSound = PreviewSound.isOnAtFirst
    @AppStorage(RadioCardChoice.orderKey) private var isShuffled = RadioCardChoice.isShuffledAtFirst
    let mix: SongMix

    var body: some View {
        MixCarousel(
            section: .radio, title: mix.kind == .account ? tr("IPTV radyoların") : tr("Radyolarda ne var?"), items: mix.cards, pause: .seconds(sounds ? 12 : 8), waitsForPlayback: sounds, finished: mix.next,
            stopAlignment: .trailing, stopInsets: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 44), stopped: {
                // Seçilen radyo da durur, sürdürünce kartlar yeniden sesli gezer.
                if radio.isHeld, radio.isOn {
                    radio.stop()
                    radio.resumeTour()
                } else {
                    radio.leaveTour()
                }
            }, rests: radio.isHeld && radio.isOn,
            resumed: { radio.resumeTour() },
            playing: {
                guard radio.isTouring, radio.isOn, let station = radio.station else { return nil }
                mix.include(station)
                return station.id
            },
            // Önce ekrandaki kartlar, sonra öteki radyolar çalar.
            lockTour: LockTour(section: .radio, isAudible: sounds) {
                let shown = mix.cards.map(\.station)
                let ids = Set(shown.map(\.id))
                return (shown + mix.stations.filter { !ids.contains($0.id) }).map { LockTrack($0) }
            }
        ) {
            HStack(spacing: 8) {
                Button(isAudible ? tr("Sesi kapat") : tr("Sesi aç"), systemImage: isAudible ? "speaker.wave.2.fill" : "speaker.slash.fill") {
                    if isAudible {
                        hasSound = false
                        // Kullanıcının seçtiği radyo da susar.
                        radio.silence()
                    } else {
                        hasSound = true
                        radio.unsilence()
                    }
                }
                .glassButton(isLit: isAudible)
                .sensoryFeedback(.impact, trigger: isAudible)
                ShuffleButton(radioIsLoading: mix.isShuffling)
            }
            .labelStyle(.iconOnly)
        } card: { card, isCentered in
            Button { radio.choose(card.station, in: mix.cards.map(\.station)) } label: { label(card) }
                .accessibilityHint(tr("Radyoyu açar"))
                .task(id: Turn(isPlaying: isCentered && sounds, requests: radio.tourRequests)) {
                    guard isCentered, sounds else { return }
                    if !radio.isOn {
                        // Hızla geçilen sekmede radyo açılmaz.
                        guard (try? await Task.sleep(for: PreviewSound.settling)) != nil else { return }
                        // Başka uygulamada müzik çalarken ses ancak kullanıcı isterse açılır.
                        if radio.tourRequests == 0, await PreviewSound.isOtherPlaying() { return }
                        await PreviewSound.activateQuietly(forRadio: true)
                        if Task.isCancelled { return }
                    }
                    radio.tour(card.station, in: mix.cards.map(\.station))
                    // Zaten çalıyorsa ses yeniden başlamaz, kartın süresi hemen işler.
                    guard radio.phase == .playing, radio.station?.id == card.id else { return }
                    Task { NotificationCenter.default.post(name: .previewStarted, object: card.id) }
                }
                .onChange(of: radio.phase) { _, phase in
                    if phase == .playing, isCentered, radio.station?.id == card.id {
                        NotificationCenter.default.post(name: .previewStarted, object: card.id)
                    }
                    // Açılmayan radyonun önünde beklenmez.
                    guard phase == .failed, isCentered, radio.isTouring else { return }
                    NotificationCenter.default.post(name: .channelPreviewFailed, object: card.id)
                }
        }
        .padding(.vertical, 8)
        .onChange(of: isShuffled, initial: true) { mix.setShuffled(isShuffled) }
    }

    /// Kullanıcı bir radyo seçince kartların kendi sesi durur.
    private var sounds: Bool { hasSound && !radio.isHeld }
    /// Seçilen radyo çalarken de ses açıktır, hoparlör çizili görünmez.
    private var isAudible: Bool { sounds || (radio.isHeld && radio.isOn) }

    private func place(of station: RadioStation) -> String {
        if station.isFromAccount { return station.tags ?? "" }
        let country = AppLanguage.locale.localizedString(forRegionCode: station.country)
        let genre = mix.kind == .genres ? RadioGenre.general.first(where: station.genres.contains)?.title : nil
        return [station.name, genre, country].compactMap { $0 }.joined(separator: " · ")
    }

    private func label(_ card: SongMix.Card) -> some View {
        let isOnAir = radio.station?.id == card.id
        return HStack(spacing: 14) {
            AsyncImage(url: card.picture ?? (isOnAir ? radio.picture : nil) ?? card.station.logo) { $0.resizable().scaledToFill() } placeholder: {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
            }
            .frame(width: 110, height: 110)
            .background(.fill.tertiary)
            .clipShape(.rect(cornerRadius: 16))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                if let song = card.song {
                    Text(song.title).font(.headline).lineLimit(2)
                    Text(song.artist).font(.subheadline).lineLimit(1)
                } else {
                    Text(card.station.name).font(.headline).lineLimit(2)
                    if isOnAir, let song = radio.song { Text(song.line).font(.subheadline).lineLimit(1) }
                }
                Text(place(of: card.station)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            // Durdur düğmesinin yeri.
            Color.clear.frame(width: StopButton.size, height: 1)
            Image(systemName: isOnAir ? "waveform" : "play.fill")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
        }
        .foregroundStyle(Color.primary)
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .cardShape(26)
    }
}
