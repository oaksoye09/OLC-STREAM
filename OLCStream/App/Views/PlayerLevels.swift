import AVFoundation
import MediaPlayer
import Observation
import SwiftUI

/// Görüntüde yukarı aşağı kaydırınca parlaklık, sağa sola kaydırınca ses değişir.
@MainActor
@Observable
final class PlayerLevels {
    enum Level { case brightness, volume }

    private enum Drag {
        case level(Level, from: Double)
        /// Canlı yayında kanal değiştiren kaydırma.
        case channel
        case ignored
    }

    static let shared = PlayerLevels()
    static let enabledKey = "kenarKaydirma"
    static let label = "Kaydırarak ses ve parlaklık"
    /// Canlı yayında soldaki bu pay kanal değiştirir.
    private static let channelShare = 0.25

    private(set) var brightness = 0.5
    private(set) var volume = 0.5
    /// Şu an kaydırılan.
    private(set) var active: Level?

    @ObservationIgnored weak var volumeView: MPVolumeView?
    @ObservationIgnored private var drag: Drag?
    @ObservationIgnored private var dragStart = CGPoint.zero
    /// Oynatıcı açılmadan önceki parlaklık.
    @ObservationIgnored private var usualBrightness: Double?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    func refresh() {
        if let screen { brightness = Double(screen.brightness) }
        volume = Double(AVAudioSession.sharedInstance().outputVolume)
    }

    func volumeChanged(to value: Float) {
        // Kaydırırken sistemden gelen gecikmiş değer çubuğu geri oynatmaz.
        if active != .volume { volume = Double(value) }
    }

    /// Üst ve alt kenar iPhone'un kendi hareketlerine ve ilerleme çubuğuna, sol kenar geri dönmeye kalır.
    static func accepts(_ start: CGPoint, in size: CGSize, bottomSpace: CGFloat) -> Bool {
        start.x > 24 && start.y > 20 && start.y < size.height - bottomSpace
    }

    func move(from start: CGPoint, by distance: CGSize, in size: CGSize, bottomSpace: CGFloat, hasChannels: Bool = false) {
        // Yarıda kesilen kaydırma bittiğini haber vermez, yenisi başka yerden başlar.
        if drag == nil || dragStart != start { begin(at: start, by: distance, in: size, bottomSpace: bottomSpace, hasChannels: hasChannels) }
        guard case .level(let level, let from)? = drag else { return }
        let change = level == .brightness
            ? -Double(distance.height) / max(160, Double(size.height) * 0.7)
            : Double(distance.width) / max(200, Double(size.width) * 0.5)
        let value = min(max(from + change, 0), 1)
        hiding?.cancel()
        active = level
        switch level {
        case .brightness:
            brightness = value
            screen?.brightness = CGFloat(value)
        case .volume:
            volume = value
            setSystemVolume(Float(value))
        }
    }

    /// Kanal değiştiren kaydırmaysa `true` döner.
    @discardableResult
    func end() -> Bool {
        defer { drag = nil }
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { active = nil }
        }
        if case .channel? = drag { return true }
        return false
    }

    /// Oynatıcıdan çıkınca telefon eski parlaklığına döner.
    func restoreBrightness() {
        guard let usualBrightness else { return }
        screen?.brightness = CGFloat(usualBrightness)
        self.usualBrightness = nil
    }

    private func begin(at start: CGPoint, by distance: CGSize, in size: CGSize, bottomSpace: CGFloat, hasChannels: Bool) {
        dragStart = start
        guard Self.accepts(start, in: size, bottomSpace: bottomSpace) else {
            drag = .ignored
            return
        }
        let isVertical = abs(distance.height) > abs(distance.width)
        let isEnabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
        if isVertical, hasChannels, !isEnabled || start.x < size.width * Self.channelShare {
            drag = .channel
            return
        }
        guard isEnabled else {
            drag = .ignored
            return
        }
        refresh()
        if isVertical, usualBrightness == nil { usualBrightness = brightness }
        drag = isVertical ? .level(.brightness, from: brightness) : .level(.volume, from: volume)
    }

    /// iPhone sesi yalnızca kendi kaydırıcısıyla değiştirtir.
    private func setSystemVolume(_ value: Float) {
        guard let slider = volumeView?.subviews.lazy.compactMap({ $0 as? UISlider }).first else { return }
        slider.setValue(value, animated: false)
        slider.sendActions(for: .valueChanged)
    }
}

extension View {
    /// Kaydırma hareketlerini ve çubuklarını ekler. `changesChannel`, soldaki dikey kaydırmanın yönünü alır.
    /// `hasOwnGesture` doğruysa kaydırmayı görünümün kendisi `PlayerLevels`'a bildirir.
    func playerLevels(
        showsBars: Bool, sideSpace: CGFloat = 14, bottomSpace: CGFloat = 20, isOn: Bool = true, hasOwnGesture: Bool = false,
        changesChannel: ((CGFloat) -> Void)? = nil
    ) -> some View {
        modifier(
            PlayerLevelsModifier(
                showsBars: showsBars, sideSpace: sideSpace, bottomSpace: bottomSpace, isOn: isOn, hasOwnGesture: hasOwnGesture,
                changesChannel: changesChannel))
    }
}

private struct PlayerLevelsModifier: ViewModifier {
    @AppStorage(PlayerLevels.enabledKey) private var isEnabled = true
    @State private var levels = PlayerLevels.shared
    @State private var size = CGSize.zero
    let showsBars: Bool
    let sideSpace: CGFloat
    let bottomSpace: CGFloat
    let isOn: Bool
    let hasOwnGesture: Bool
    let changesChannel: ((CGFloat) -> Void)?

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { drag in
                guard isOn else { return }
                levels.move(
                    from: drag.startLocation, by: drag.translation, in: size, bottomSpace: bottomSpace,
                    hasChannels: changesChannel != nil)
            }
            .onEnded { drag in
                let height = drag.translation.height
                if levels.end(), isOn, abs(height) > 30 { changesChannel?(height) }
            }
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            // Parmak bir tuşun üstünden başlasa da kaydırma çalışır.
            .simultaneousGesture(swipe, including: hasOwnGesture ? .subviews : .all)
            .background { VolumeSlider().frame(width: 1, height: 1).accessibilityHidden(true) }
            .overlay {
                HStack {
                    if isShown(.volume) { LevelBar(symbol: volumeSymbol, value: levels.volume) }
                    Spacer(minLength: 0)
                    if isShown(.brightness) { LevelBar(symbol: "sun.max.fill", value: levels.brightness) }
                }
                .padding(.horizontal, sideSpace)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .animation(.easeOut(duration: 0.2), value: levels.active)
            }
            .onAppear { levels.refresh() }
            .onReceive(AVAudioSession.sharedInstance().publisher(for: \.outputVolume).receive(on: DispatchQueue.main)) {
                levels.volumeChanged(to: $0)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                levels.restoreBrightness()
            }
            .onDisappear { levels.restoreBrightness() }
    }

    private var volumeSymbol: String { levels.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill" }

    private func isShown(_ level: PlayerLevels.Level) -> Bool {
        isEnabled && isOn && (showsBars || levels.active == level)
    }
}

private struct LevelBar: View {
    let symbol: String
    let value: Double

    var body: some View {
        VStack(spacing: 8) {
            Capsule()
                .fill(.white.opacity(0.3))
                .overlay(alignment: .bottom) {
                    GeometryReader { bar in
                        Capsule()
                            .fill(.white)
                            .frame(height: bar.size.height * value)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .frame(width: 5, height: 84)
            Image(systemName: symbol).font(.caption).frame(height: 16)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 3)
        .frame(width: 28)
        .transition(.opacity)
    }
}

/// Ekranda görünmeyen sistem ses kaydırıcısı. Ekranda bulunduğu sürece iPhone kendi ses göstergesini çıkarmaz.
private struct VolumeSlider: UIViewRepresentable {
    final class Host: UIView {
        private weak var navigation: UINavigationController?

        /// iOS 26'da sayfanın her yerinden sağa kaydırmak geri döner, oynatıcıda sesi açmakla karışır.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard #available(iOS 26, *) else { return }
            navigation?.interactiveContentPopGestureRecognizer?.isEnabled = true
            navigation = nil
            guard window != nil else { return }
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController, let found = controller.navigationController {
                    navigation = found
                    found.interactiveContentPopGestureRecognizer?.isEnabled = false
                    return
                }
                responder = current.next
            }
        }
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        let slider = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        slider.alpha = 0.01
        host.clipsToBounds = true
        host.isUserInteractionEnabled = false
        host.addSubview(slider)
        PlayerLevels.shared.volumeView = slider
        return host
    }

    func updateUIView(_ host: Host, context: Context) {}
}
