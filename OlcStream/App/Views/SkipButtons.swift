import AVFoundation
import StreamCore
import SwiftUI

/// Uzun aradan sonra açılan yeni bölümün başında bir önceki bölümün özeti. Dokununca kapanır.
struct RecapCard: View {
    let episode: Episode
    @AppStorage(LiveSettings.recap) private var isOn = true
    @State private var isShown = true

    var body: some View {
        if isOn, isShown, let plot = episode.plot, !plot.isEmpty {
            Button { hide() } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(tr("Önceki bölümlerde")).font(.headline)
                        Spacer()
                        Image(systemName: "xmark").font(.footnote.weight(.semibold))
                    }
                    Text(episode.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(plot).font(.footnote).lineLimit(5)
                }
                .multilineTextAlignment(.leading)
                .foregroundStyle(.white)
                .padding(14)
                .frame(maxWidth: 420)
                .background(.black.opacity(0.7), in: .rect(cornerRadius: 18))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(tr("Kapatır"))
            .transition(.opacity)
            .task {
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { hide() }
            }
        }
    }

    private func hide() {
        withAnimation { isShown = false }
    }
}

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
                label(tr("Sonraki bölüm"), "forward.end.fill", action: playNext)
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
        case .intro: tr("Jeneriği atla")
        case .recap: tr("Özeti atla")
        case .credits: tr("Kapanışı atla")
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
