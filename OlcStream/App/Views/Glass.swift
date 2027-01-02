import SwiftUI

/// iOS 26 ve sonrasının cam görünümü. Eski sürümlerde buzlu zemin kullanılır.
extension View {
    /// `isInteractive`, dokununca parlayan düğmeler içindir.
    @ViewBuilder
    func glass(in shape: some Shape, isInteractive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(isInteractive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// Ekranın asıl düğmesi.
    func mainButton() -> some View { modifier(MainButton()) }

    /// İkinci derecedeki düğmeler.
    @ViewBuilder
    func glassButton() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// Açıkken veya basılınca menü rengiyle dolan düğme.
    @ViewBuilder
    func glassButton(isLit: Bool) -> some View {
        if isLit { mainButton() } else { glassButton() }
    }

    /// Aşağı kaydırınca alt menü küçülür, içeriğe yer açılır.
    @ViewBuilder
    func shrinkingTabBar() -> some View {
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    /// Afiş ve kartların köşesi, ince kenarı ve gölgesi.
    func cardShape(_ radius: CGFloat = 16) -> some View {
        clipShape(.rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
    }
}

/// Menü rengiyle dolan düğme. Yazısı beyazdır, bu yüzden açık renkler (siyah beyaz, gümüş, camgöbeği) koyultulur.
private struct MainButton: ViewModifier {
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.foregroundStyle(.white).buttonStyle(.glassProminent).tint(fill)
        } else {
            content.foregroundStyle(.white).buttonStyle(.borderedProminent).tint(fill)
        }
    }

    private var fill: Color {
        let tint = environment.menuTint.resolve(in: environment)
        let light = 0.2126 * tint.linearRed + 0.7152 * tint.linearGreen + 0.0722 * tint.linearBlue
        guard light > 0.5 else { return environment.menuTint }
        let share = 0.2 / light
        return Color(
            .sRGBLinear, red: Double(tint.linearRed * share), green: Double(tint.linearGreen * share), blue: Double(tint.linearBlue * share))
    }
}

extension EnvironmentValues {
    private struct MenuTintKey: EnvironmentKey {
        static let defaultValue = Color.accentColor
    }

    /// Seçilen menü rengi. `.tint` ortamdan okunamadığı için ayrıca verilir.
    var menuTint: Color {
        get { self[MenuTintKey.self] }
        set { self[MenuTintKey.self] = newValue }
    }
}

/// Görüntünün üstündeki simgeler. Düğmenin dışına verilen boy dokunmayı büyütmez, bu yüzden boy simgenin kendisindedir.
struct WideTapStyle: ButtonStyle {
    var width: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: width, minHeight: 44)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Dokununca zemini koyulaşan liste satırı.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear))
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == CardButtonStyle {
    static var card: CardButtonStyle { CardButtonStyle() }
}

extension ButtonStyle where Self == RowButtonStyle {
    static var row: RowButtonStyle { RowButtonStyle() }
}

/// Büyük kartın köşesindeki oynat işareti.
struct PlayBadge: View {
    var body: some View {
        Image(systemName: "play.fill")
            .font(.title3)
            .frame(width: 46, height: 46)
            .glass(in: .circle)
            .accessibilityHidden(true)
    }
}
