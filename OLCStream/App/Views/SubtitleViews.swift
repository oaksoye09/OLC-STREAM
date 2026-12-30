import StreamCore
import SwiftUI

/// Görüntünün üzerindeki altyazı. `time`, videonun o andaki saniyesidir.
struct CaptionView: View {
    let subtitles: OnlineSubtitles
    let time: @MainActor () -> Double
    /// Altyazı sesli okunurken `true` gelir.
    var speaking: (Bool) -> Void = { _ in }
    @AppStorage(SubtitleStyle.positionKey) private var position = SubtitleStyle.Position.low.rawValue
    @AppStorage(SubtitleReader.storageKey) private var readsAloud = false
    @State private var reader = SubtitleReader()

    var body: some View {
        if let subtitle = subtitles.subtitle {
            let position = SubtitleStyle.Position(rawValue: position) ?? .low
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let cue = subtitle.cue(at: time() - subtitles.delay)
                ZStack {
                    if let cue {
                        CaptionText(text: cue.text)
                            .padding(.horizontal)
                            .padding(.bottom, position.padding)
                    }
                }
                .onChange(of: cue) { _, cue in
                    // Yazı bitince okuma kesilmez, sıradaki yazı gelince ona geçilir.
                    guard readsAloud, let cue else { return }
                    reader.speakingChanged = speaking
                    reader.read(cue.text, language: subtitles.selected?.language, seconds: cue.end - cue.start)
                }
            }
            .onChange(of: readsAloud) { if !readsAloud { reader.stop() } }
            .onDisappear { reader.stop() }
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
    @AppStorage(SubtitleStyle.weightKey) private var weight = SubtitleStyle.Weight.semibold
    @AppStorage(SubtitleStyle.fontKey) private var font = SubtitleStyle.Family.standard
    @AppStorage(SubtitleStyle.edgeKey) private var edge = SubtitleStyle.Edge.shadow

    var body: some View {
        Text(text)
            .font(size.font.weight(weight.weight))
            .fontDesign(font.design)
            .foregroundStyle(color.color)
            .multilineTextAlignment(.center)
            .modifier(EdgeEffect(edge: edge))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.black.opacity(background.opacity), in: .rect(cornerRadius: 6))
    }
}

private struct EdgeEffect: ViewModifier {
    let edge: SubtitleStyle.Edge

    func body(content: Content) -> some View {
        switch edge {
        case .none: content
        case .shadow: content.shadow(color: .black, radius: 2)
        case .outline:
            // Dört yöne keskin gölge, harflerin çevresinde çizgi gibi görünür.
            content
                .shadow(color: .black, radius: 0, x: 1.2, y: 1.2)
                .shadow(color: .black, radius: 0, x: -1.2, y: -1.2)
                .shadow(color: .black, radius: 0, x: 1.2, y: -1.2)
        }
    }
}

/// Ayarların saklandığı anahtarlar ve seçenekler.
enum SubtitleStyle {
    static let colorKey = "altyaziRengi"
    static let backgroundKey = "altyaziZemini"
    static let sizeKey = "altyaziBoyutu"
    static let weightKey = "altyaziKalinligi"
    static let fontKey = "altyaziYazisi"
    static let edgeKey = "altyaziKenari"
    static let positionKey = "altyaziKonumu"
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

    enum Weight: String, CaseIterable, Identifiable {
        case light, regular, semibold, heavy

        var id: Self { self }
        var name: String {
            switch self {
            case .light: "İnce"
            case .regular: "Normal"
            case .semibold: "Kalın"
            case .heavy: "Çok kalın"
            }
        }
        var weight: Font.Weight {
            switch self {
            case .light: .light
            case .regular: .regular
            case .semibold: .semibold
            case .heavy: .heavy
            }
        }
    }

    enum Family: String, CaseIterable, Identifiable {
        case standard, rounded, serif, monospaced

        var id: Self { self }
        var name: String {
            switch self {
            case .standard: "Standart"
            case .rounded: "Yuvarlak"
            case .serif: "Kitap"
            case .monospaced: "Daktilo"
            }
        }
        var design: Font.Design {
            switch self {
            case .standard: .default
            case .rounded: .rounded
            case .serif: .serif
            case .monospaced: .monospaced
            }
        }
    }

    enum Edge: String, CaseIterable, Identifiable {
        case none, shadow, outline

        var id: Self { self }
        var name: String {
            switch self {
            case .none: "Yok"
            case .shadow: "Gölge"
            case .outline: "Kenar çizgisi"
            }
        }
    }

    enum Position: String, CaseIterable, Identifiable {
        case low, middle, high

        var id: Self { self }
        var name: String {
            switch self {
            case .low: "Altta"
            case .middle: "Biraz yukarıda"
            case .high: "Yukarıda"
            }
        }
        var padding: CGFloat {
            switch self {
            case .low: 24
            case .middle: 56
            case .high: 96
            }
        }
    }

    enum Background: String, CaseIterable, Identifiable {
        case none, light, translucent, dark, black

        var id: Self { self }
        var name: String {
            switch self {
            case .none: "Yok"
            case .light: "%25"
            case .translucent: "%50"
            case .dark: "%75"
            case .black: "Siyah"
            }
        }
        var opacity: Double {
            switch self {
            case .none: 0
            case .light: 0.25
            case .translucent: 0.5
            case .dark: 0.75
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
    @AppStorage(SubtitleStyle.weightKey) private var weight = SubtitleStyle.Weight.semibold
    @AppStorage(SubtitleStyle.fontKey) private var font = SubtitleStyle.Family.standard
    @AppStorage(SubtitleStyle.edgeKey) private var edge = SubtitleStyle.Edge.shadow
    @AppStorage(SubtitleStyle.positionKey) private var position = SubtitleStyle.Position.low
    @AppStorage(SubtitleStyle.languageKey) private var language = ""
    @AppStorage(SubtitleReader.storageKey) private var readsAloud = false

    var body: some View {
        List {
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
                Picker("Yazı tipi", selection: $font) {
                    ForEach(SubtitleStyle.Family.allCases) { Text($0.name).tag($0) }
                }
                Picker("Kalınlık", selection: $weight) {
                    ForEach(SubtitleStyle.Weight.allCases) { Text($0.name).tag($0) }
                }
                Picker("Harf kenarı", selection: $edge) {
                    ForEach(SubtitleStyle.Edge.allCases) { Text($0.name).tag($0) }
                }
                Picker("Konum", selection: $position) {
                    ForEach(SubtitleStyle.Position.allCases) { Text($0.name).tag($0) }
                }
                Button("Görünümü sıfırla") {
                    color = .white
                    background = .translucent
                    size = .medium
                    font = .standard
                    weight = .semibold
                    edge = .shadow
                    position = .low
                }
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
            Section {
                Toggle("Altyazıyı sesli oku", isOn: $readsAloud)
            } footer: {
                Text("Telefon altyazıyı kendi sesiyle okur. Film iPhone'un oynatıcısında açıldıysa o sırada sesi kısılır, öteki oynatıcılarda kısılmaz. OpenSubtitles'tan gelen ve Dosyalar'dan yüklediğin altyazıda çalışır. Daha doğal bir ses için iPhone'un Ayarlar > Erişilebilirlik bölümündeki konuşma ayarlarından yeni ses indirebilirsin.")
            }
        }
        // Ön izleme, ayarlar kaydırılırken de görünür.
        .safeAreaInset(edge: .top, spacing: 0) {
            CaptionText(text: "Örnek altyazı metni")
                .frame(maxWidth: .infinity, minHeight: 90)
                .background(Color.gray, in: .rect(cornerRadius: 20))
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Ön izleme")
        }
        .navigationTitle("Altyazı")
        .navigationBarTitleDisplayMode(.inline)
    }
}
