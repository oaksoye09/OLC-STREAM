import AVFoundation
import MediaPlayer
import Observation
import SwiftUI

/// Görüntünün sol kenarında yukarı aşağı kaydırınca parlaklık, sağ kenarında ses değişir.
@MainActor
@Observable
final class PlayerLevels {
    enum Level { case brightness, volume }

    private enum Drag {
        case level(Level, from: Double)
        case middle
        case ignored
    }

    static let shared = PlayerLevels()
    static let enabledKey = "kenarKaydirma"
    static let label = "Kenarlardan ses ve parlaklık"
    /// Kenar şeritlerinin ekrandaki payı. Ortası canlı yayında kanal değiştirir.
    private static let edge = 0.25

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

    func move(from start: CGPoint, by distance: CGSize, in size: CGSize) {
        // Yarıda kesilen kaydırma bittiğini haber vermez, yenisi başka yerden başlar.
        if drag == nil || dragStart != start { begin(at: start, by: distance, in: size) }
        guard case .level(let level, let from)? = drag else { return }
        let value = min(max(from - Double(distance.height) / max(160, Double(size.height) * 0.7), 0), 1)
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

    /// Kaydırma ortada yapıldıysa `true` döner.
    @discardableResult
    func end() -> Bool {
        defer { drag = nil }
        hiding?.cancel()
        hiding = Task {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { active = nil }
        }
        if case .middle? = drag { return true }
        return false
    }

    /// Oynatıcıdan çıkınca telefon eski parlaklığına döner.
    func restoreBrightness() {
        guard let usualBrightness else { return }
        screen?.brightness = CGFloat(usualBrightness)
        self.usualBrightness = nil
    }

    private func begin(at start: CGPoint, by distance: CGSize, in size: CGSize) {
        dragStart = start
        // Ekranın en üstü ve en altı iPhone'un kendi hareketlerine kalır.
        guard abs(distance.height) > abs(distance.width), start.y > 20, start.y < size.height - 20 else {
            drag = .ignored
            return
        }
        guard UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true else {
            drag = .middle
            return
        }
        refresh()
        if start.x < size.width * Self.edge {
            if usualBrightness == nil { usualBrightness = brightness }
            drag = .level(.brightness, from: brightness)
        } else if start.x > size.width * (1 - Self.edge) {
            drag = .level(.volume, from: volume)
        } else {
            drag = .middle
        }
    }

    /// iPhone sesi yalnızca kendi kaydırıcısıyla değiştirtir.
    private func setSystemVolume(_ value: Float) {
        guard let slider = volumeView?.subviews.lazy.compactMap({ $0 as? UISlider }).first else { return }
        slider.setValue(value, animated: false)
        slider.sendActions(for: .valueChanged)
    }
}

extension View {
    /// Kenar kaydırmalarını ve çubuklarını ekler. `middle`, ortadaki dikey kaydırmanın yönünü alır.
    func playerLevels(
        showsBars: Bool, sideSpace: CGFloat = 14, isOn: Bool = true, middle: ((CGFloat) -> Void)? = nil
    ) -> some View {
        modifier(PlayerLevelsModifier(showsBars: showsBars, sideSpace: sideSpace, isOn: isOn, middle: middle))
    }
}

private struct PlayerLevelsModifier: ViewModifier {
    @AppStorage(PlayerLevels.enabledKey) private var isEnabled = true
    @State private var levels = PlayerLevels.shared
    @State private var size = CGSize.zero
    let showsBars: Bool
    let sideSpace: CGFloat
    let isOn: Bool
    let middle: ((CGFloat) -> Void)?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .gesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { if isOn { levels.move(from: $0.startLocation, by: $0.translation, in: size) } }
                    .onEnded { drag in
                        let move = drag.translation
                        if levels.end(), isOn, abs(move.height) > max(30, abs(move.width)) { middle?(move.height) }
                    }
            )
            .background { VolumeSlider().frame(width: 1, height: 1).accessibilityHidden(true) }
            .overlay {
                HStack {
                    if isShown(.brightness) { LevelBar(symbol: "sun.max.fill", value: levels.brightness) }
                    Spacer(minLength: 0)
                    if isShown(.volume) { LevelBar(symbol: volumeSymbol, value: levels.volume) }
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
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.alpha = 0.01
        view.clipsToBounds = true
        view.isUserInteractionEnabled = false
        PlayerLevels.shared.volumeView = view
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
