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
                    CaptionText(text: text)
                        .padding(.horizontal)
                        .padding(.bottom, 24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
        }
    }
}

/// Seçilen görünümle altyazı yazısı.
private struct CaptionText: View {
    let text: String
    @AppStorage(SubtitleStyle.colorKey) private var color = SubtitleStyle.TextColor.white
    @AppStorage(SubtitleStyle.backgroundKey) private var background = SubtitleStyle.Background.translucent
    @AppStorage(SubtitleStyle.sizeKey) private var size = SubtitleStyle.Size.medium
    @AppStorage(SubtitleStyle.boldKey) private var isBold = true

    var body: some View {
        Text(text)
            .font(size.font.weight(isBold ? .semibold : .regular))
            .foregroundStyle(color.color)
            .multilineTextAlignment(.center)
            .shadow(color: .black, radius: 2)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.black.opacity(background.opacity), in: .rect(cornerRadius: 6))
    }
}

/// Ayarların saklandığı anahtarlar ve seçenekler.
enum SubtitleStyle {
    static let colorKey = "altyaziRengi"
    static let backgroundKey = "altyaziZemini"
    static let sizeKey = "altyaziBoyutu"
    static let boldKey = "altyaziKalin"
    static let languageKey = "altyaziDili"

    /// Film açılınca kendiliğinden gelecek altyazının dili.
    static var automaticLanguage: String? {
        let code = UserDefaults.standard.string(forKey: languageKey) ?? ""
        return code.isEmpty ? nil : code
    }

    enum TextColor: String, CaseIterable, Identifiable {
        case white, yellow, green, cyan

        var id: Self { self }
        var name: String {
            switch self {
            case .white: "Beyaz"
            case .yellow: "Sarı"
            case .green: "Yeşil"
            case .cyan: "Camgöbeği"
            }
        }
        var color: Color {
            switch self {
            case .white: .white
            case .yellow: .yellow
            case .green: .green
            case .cyan: .cyan
            }
        }
    }

    enum Background: String, CaseIterable, Identifiable {
        case none, translucent, black

        var id: Self { self }
        var name: String {
            switch self {
            case .none: "Yok"
            case .translucent: "Yarı saydam"
            case .black: "Siyah"
            }
        }
        var opacity: Double {
            switch self {
            case .none: 0
            case .translucent: 0.45
            case .black: 1
            }
        }
    }

    enum Size: String, CaseIterable, Identifiable {
        case small, medium, large, huge

        var id: Self { self }
        var name: String {
            switch self {
            case .small: "Küçük"
            case .medium: "Orta"
            case .large: "Büyük"
            case .huge: "Çok büyük"
            }
        }
        var font: Font {
            switch self {
            case .small: .callout
            case .medium: .title3
            case .large: .title
            case .huge: .largeTitle
            }
        }
    }
}

struct SubtitleSettingsView: View {
    @AppStorage(SubtitleStyle.colorKey) private var color = SubtitleStyle.TextColor.white
    @AppStorage(SubtitleStyle.backgroundKey) private var background = SubtitleStyle.Background.translucent
    @AppStorage(SubtitleStyle.sizeKey) private var size = SubtitleStyle.Size.medium
    @AppStorage(SubtitleStyle.boldKey) private var isBold = true
    @AppStorage(SubtitleStyle.languageKey) private var language = ""

    var body: some View {
        List {
            Section("Ön izleme") {
                CaptionText(text: "Örnek altyazı metni")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .listRowBackground(Color.gray)
            }
            Section("Görünüm") {
                Picker("Yazı rengi", selection: $color) {
                    ForEach(SubtitleStyle.TextColor.allCases) { Text($0.name).tag($0) }
                }
                Picker("Arka plan", selection: $background) {
                    ForEach(SubtitleStyle.Background.allCases) { Text($0.name).tag($0) }
                }
                Picker("Yazı boyutu", selection: $size) {
                    ForEach(SubtitleStyle.Size.allCases) { Text($0.name).tag($0) }
                }
                Toggle("Kalın", isOn: $isBold)
            }
            Section {
                Picker("Kendiliğinden aç", selection: $language) {
                    Text("Kapalı").tag("")
                    Text("Türkçe").tag("tur")
                    Text("İngilizce").tag("eng")
                }
            } footer: {
                Text("Film veya bölüm açılınca bu dildeki altyazı OpenSubtitles'tan gelir, giriş gerekmez. Görünüm bu altyazılar içindir, videonun içindeki altyazıyı oynatıcı kendisi çizer.")
            }
        }
        .navigationTitle("Altyazı")
        .navigationBarTitleDisplayMode(.inline)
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
