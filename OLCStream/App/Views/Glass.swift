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
    @ViewBuilder
    func mainButton() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }

    /// İkinci derecedeki düğmeler.
    @ViewBuilder
    func glassButton() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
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

/// Dokununca hafifçe küçülen kart.
struct CardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.35), value: configuration.isPressed)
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
