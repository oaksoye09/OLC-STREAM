import StreamCore
import SwiftUI

/// Görüntünün üzerindeki altyazı. `time`, videonun o andaki saniyesidir.
struct CaptionView: View {
    let subtitles: OnlineSubtitles
    let time: @MainActor () -> Double

    var body: some View {
        if let subtitle = subtitles.subtitle {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                if let text = subtitle.text(at: time() - subtitles.delay) {
                    Text(text)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .shadow(color: .black, radius: 2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.45), in: .rect(cornerRadius: 6))
                        .padding(.horizontal)
                        .padding(.bottom, 24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
        }
    }
}

/// OpenSubtitles'tan altyazı seçme ve konuşmaya göre kaydırma.
struct SubtitleMenu: View {
    let subtitles: OnlineSubtitles

    var body: some View {
        Menu("Altyazı bul", systemImage: "captions.bubble") {
            if subtitles.selected != nil {
                Section("Kayma: \(subtitles.delay.formatted(.number.precision(.fractionLength(1)))) sn") {
                    Button("Yazı geç geliyor, öne al", systemImage: "backward") { subtitles.delay -= 0.5 }
                    Button("Yazı erken geliyor, geciktir", systemImage: "forward") { subtitles.delay += 0.5 }
                }
                .menuActionDismissBehavior(.disabled)
                Button("Altyazıyı kapat", systemImage: "xmark") { select(nil) }
            }
            switch subtitles.state {
            case .idle, .loading: Text("Altyazılar aranıyor…")
            case .unavailable(let reason): Text(reason)
            case .ready: EmptyView()
            }
            language("Türkçe", code: "tur")
            language("İngilizce", code: "eng")
        }
    }

    @ViewBuilder
    private func language(_ name: String, code: String) -> some View {
        let options = subtitles.options.filter { $0.language == code }
        if !options.isEmpty {
            Menu("\(name) (\(options.count))") {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    let title = option.release.isEmpty ? "\(name) \(index + 1)" : option.release
                    if option == subtitles.selected {
                        Button(title, systemImage: "checkmark") { select(option) }
                    } else {
                        Button(title) { select(option) }
                    }
                }
            }
        }
    }

    private func select(_ option: SubtitleOption?) {
        Task { await subtitles.select(option) }
    }
}
