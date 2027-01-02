import StreamCore
import SwiftUI

/// Görüntünün üzerindeki altyazı. `time`, videonun o andaki saniyesidir.
struct CaptionView: View {
    let subtitles: OnlineSubtitles
    let time: @MainActor () -> Double
    /// Altyazı sesli okunurken `true` gelir.
    var speaking: (Bool) -> Void = { _ in }
    @AppStorage(SubtitleStyle.heightStepKey) private var height = SubtitleStyle.firstHeight
    @AppStorage(SubtitleReader.storageKey) private var readsAloud = false
    @State private var reader = SubtitleReader()

    var body: some View {
        if let subtitle = subtitles.subtitle {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let cue = subtitle.cue(at: time() - subtitles.delay)
                ZStack {
                    if let cue {
                        CaptionText(text: cue.text)
                            .padding(.horizontal)
                            .padding(.bottom, SubtitleStyle.padding(height))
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
    @AppStorage(SubtitleStyle.sizeStepKey) private var size = SubtitleStyle.firstSize
    @AppStorage(SubtitleStyle.weightKey) private var weight = SubtitleStyle.Weight.semibold
    @AppStorage(SubtitleStyle.fontKey) private var font = SubtitleStyle.Family.standard
    @AppStorage(SubtitleStyle.edgeKey) private var edge = SubtitleStyle.Edge.shadow
    @ScaledMetric(relativeTo: .title3) private var unit = 2.0

    var body: some View {
        Text(text)
            .font(.system(size: unit * Double(10 + size), weight: weight.weight))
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
    static let sizeStepKey = "altyaziBoyutAdimi"
    static let heightStepKey = "altyaziKonumAdimi"
    static let sizeSteps = -5...10
    static let heightSteps = -3...20

    /// Eski sürümde seçilen boyut ve konum sayıya çevrilir.
    static var firstSize: Int {
        switch UserDefaults.standard.string(forKey: sizeKey).flatMap(Size.init(rawValue:)) ?? .medium {
        case .small: -2
        case .medium: 0
        case .large: 4
        case .huge: 7
        }
    }
    static var firstHeight: Int {
        switch UserDefaults.standard.string(forKey: positionKey).flatMap(Position.init(rawValue:)) ?? .low {
        case .low: 0
        case .middle: 4
        case .high: 9
        }
    }
    static func padding(_ height: Int) -> CGFloat { CGFloat(24 + 8 * height) }

    static let languages = ["tur", "eng", "ger", "spa", "por", "rus", "bul", "ara", "fre", "ita"]
    static let languageNames = [
        "tur": tr("Türkçe"), "eng": tr("İngilizce"), "ger": tr("Almanca"), "spa": tr("İspanyolca"), "por": tr("Portekizce"),
        "rus": tr("Rusça"), "bul": tr("Bulgarca"), "ara": tr("Arapça"), "fre": tr("Fransızca"), "ita": tr("İtalyanca"),
    ]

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
            case .white: tr("Beyaz")
            case .yellow: tr("Sarı")
            case .green: tr("Yeşil")
            case .cyan: tr("Camgöbeği")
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
            case .light: tr("İnce")
            case .regular: tr("Normal")
            case .semibold: tr("Kalın")
            case .heavy: tr("Çok kalın")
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
            case .standard: tr("Standart")
            case .rounded: tr("Yuvarlak")
            case .serif: tr("Kitap")
            case .monospaced: tr("Daktilo")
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
            case .none: tr("Yok")
            case .shadow: tr("Gölge")
            case .outline: tr("Kenar çizgisi")
            }
        }
    }

    /// Yalnızca eski ayarı okumak için.
    enum Position: String { case low, middle, high }

    enum Background: String, CaseIterable, Identifiable {
        case none, light, translucent, dark, black

        var id: Self { self }
        var name: String {
            switch self {
            case .none: tr("Yok")
            case .light: "%25"
            case .translucent: "%50"
            case .dark: "%75"
            case .black: tr("Siyah")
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

    /// Yalnızca eski ayarı okumak için.
    enum Size: String { case small, medium, large, huge }
}

struct SubtitleSettingsView: View {
    @AppStorage(SubtitleStyle.colorKey) private var color = SubtitleStyle.TextColor.white
    @AppStorage(SubtitleStyle.backgroundKey) private var background = SubtitleStyle.Background.translucent
    @AppStorage(SubtitleStyle.sizeStepKey) private var size = SubtitleStyle.firstSize
    @AppStorage(SubtitleStyle.weightKey) private var weight = SubtitleStyle.Weight.semibold
    @AppStorage(SubtitleStyle.fontKey) private var font = SubtitleStyle.Family.standard
    @AppStorage(SubtitleStyle.edgeKey) private var edge = SubtitleStyle.Edge.shadow
    @AppStorage(SubtitleStyle.heightStepKey) private var height = SubtitleStyle.firstHeight
    @AppStorage(SubtitleStyle.languageKey) private var language = ""
    @AppStorage(SubtitleReader.storageKey) private var readsAloud = false

    var body: some View {
        List {
            Section(tr("Görünüm")) {
                Picker(tr("Yazı rengi"), selection: $color) {
                    ForEach(SubtitleStyle.TextColor.allCases) { Text($0.name).tag($0) }
                }
                Picker(tr("Arka plan"), selection: $background) {
                    ForEach(SubtitleStyle.Background.allCases) { Text($0.name).tag($0) }
                }
                Stepper(value: $size, in: SubtitleStyle.sizeSteps) {
                    LabeledContent(tr("Yazı boyutu"), value: size == 0 ? "0 (normal)" : size.formatted())
                }
                Picker(tr("Yazı tipi"), selection: $font) {
                    ForEach(SubtitleStyle.Family.allCases) { Text($0.name).tag($0) }
                }
                Picker(tr("Kalınlık"), selection: $weight) {
                    ForEach(SubtitleStyle.Weight.allCases) { Text($0.name).tag($0) }
                }
                Picker(tr("Harf kenarı"), selection: $edge) {
                    ForEach(SubtitleStyle.Edge.allCases) { Text($0.name).tag($0) }
                }
                Stepper(value: $height, in: SubtitleStyle.heightSteps) {
                    LabeledContent(tr("Konum"), value: heightName)
                }
                Button(tr("Görünümü sıfırla")) {
                    color = .white
                    background = .translucent
                    size = 0
                    font = .standard
                    weight = .semibold
                    edge = .shadow
                    height = 0
                }
            }
            Section {
                Picker(tr("Kendiliğinden aç"), selection: $language) {
                    Text(tr("Kapalı")).tag("")
                    ForEach(SubtitleStyle.languages, id: \.self) { code in
                        Text(SubtitleStyle.languageNames[code] ?? code).tag(code)
                    }
                }
            } footer: {
                Text(tr("Film veya bölüm açılınca bu dildeki altyazı OpenSubtitles'tan gelir, giriş gerekmez. Görünüm bu altyazılar içindir, videonun içindeki altyazıyı oynatıcı kendisi çizer."))
            }
            Section {
                Toggle(tr("Altyazıyı sesli oku"), isOn: $readsAloud)
            } footer: {
                Text(tr("Telefon altyazıyı kendi sesiyle okur. Film iPhone'un oynatıcısında açıldıysa o sırada sesi kısılır, öteki oynatıcılarda kısılmaz. OpenSubtitles'tan gelen ve Dosyalar'dan yüklediğin altyazıda çalışır. Daha doğal bir ses için iPhone'un Ayarlar > Erişilebilirlik bölümündeki konuşma ayarlarından yeni ses indirebilirsin."))
            }
        }
        // Ön izleme, ayarlar kaydırılırken de görünür.
        .safeAreaInset(edge: .top, spacing: 0) {
            CaptionText(text: tr("Örnek altyazı metni"))
                .frame(maxWidth: .infinity, minHeight: 90)
                .background(Color.gray, in: .rect(cornerRadius: 20))
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(.systemGroupedBackground))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tr("Ön izleme"))
        }
        .navigationTitle(tr("Altyazı"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var heightName: String {
        if height == 0 { return "0 (normal)" }
        return height > 0 ? tr("\(height) (yukarı)") : tr("\(height) (aşağı)")
    }
}
