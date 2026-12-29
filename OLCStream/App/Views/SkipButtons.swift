import AVFoundation
import StreamCore
import SwiftUI

/// Jenerik sırasında "Jeneriği atla", bölümün sonunda "Sonraki bölüm" düğmesi.
struct SkipButtons: View {
    /// Bölümün bitmesine bu kadar saniye kala sonraki bölüm önerilir.
    private static let lastSeconds = 40.0

    let skips: [SkipSpan]
    let playNext: (() -> Void)?
    let position: @MainActor () -> (Double, Double)?
    let seek: (Double) -> Void
    @AppStorage(LiveSettings.skipButton) private var showsSkip = true
    @AppStorage(LiveSettings.nextButton) private var showsNext = true

    var body: some View {
        if (showsSkip && !skips.isEmpty) || (showsNext && playNext != nil) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in button }
        }
    }

    @ViewBuilder private var button: some View {
        if let (time, length) = position() {
            let span = showsSkip ? skips.first { $0.start <= time && time < $0.end - 1 } : nil
            // Kısa videoda düğme baştan beri durmasın.
            let isEnding = length > 5 * 60 && length - time < Self.lastSeconds
            if let playNext, showsNext, isEnding || span?.kind == .credits {
                label("Sonraki bölüm", "forward.end.fill", action: playNext)
            } else if let span {
                label(Self.title(of: span.kind), "forward.fill") { seek(min(span.end, length)) }
            }
        }
    }

    private func label(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(.black.opacity(0.65), in: .capsule)
            .contentShape(.capsule)
            .buttonStyle(.plain)
    }

    private static func title(of kind: SkipSpan.Kind) -> String {
        switch kind {
        case .intro: "Jeneriği atla"
        case .recap: "Özeti atla"
        case .credits: "Kapanışı atla"
        }
    }
}

/// Telefonun sesi sıfıra inince altyazıyı açar, ses gelince kendi açtığını kapatır.
struct MutedSubtitles: ViewModifier {
    let subtitles: OnlineSubtitles?
    @AppStorage(LiveSettings.mutedSubtitles) private var isOn = false
    @State private var hasOpened = false

    func body(content: Content) -> some View {
        content.task(id: isOn) {
            guard isOn, subtitles != nil else { return }
            while !Task.isCancelled {
                await check()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func check() async {
        guard let subtitles else { return }
        let isMuted = AVAudioSession.sharedInstance().outputVolume == 0
        if isMuted, !hasOpened, subtitles.selected == nil, subtitles.ownFile == nil {
            // Türkçe listede başta gelir.
            guard let first = subtitles.options.first else { return }
            hasOpened = true
            await subtitles.select(first)
        } else if !isMuted, hasOpened {
            hasOpened = false
            await subtitles.select(nil)
        }
    }
}
