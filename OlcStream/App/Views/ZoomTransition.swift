import SwiftUI

/// Dokunulan afişin film sayfasına büyüyerek açılması, geri dönünce yerine küçülmesi.
/// Aynı film birkaç sırada görünebildiği için filmin değil, dokunulan kartın kimliği kullanılır.
@MainActor
final class CardZoom {
    private var card: UUID?
    private var touchedAt = Date.distantPast

    func touch(_ card: UUID) {
        self.card = card
        touchedAt = .now
    }

    /// Az önce dokunulan kart. Sayfa bir listeden açıldıysa boştur.
    var source: UUID? {
        touchedAt.timeIntervalSinceNow > -1 ? card : nil
    }
}

struct ZoomContext {
    let zoom: CardZoom
    let namespace: Namespace.ID
}

extension EnvironmentValues {
    @Entry var zoomContext: ZoomContext?
}

extension View {
    /// Bütün sekmelerin üstünde bir kez kullanılır.
    func cardZoomRoot() -> some View { modifier(ZoomRoot()) }

    /// Kartın büyüyerek dönüştüğü sayfa.
    func opensFromCard() -> some View { modifier(ZoomPage()) }

    @ViewBuilder
    fileprivate func zoomSource(_ card: UUID, _ context: ZoomContext?) -> some View {
        if #available(iOS 18, *), let context {
            matchedTransitionSource(id: card, in: context.namespace)
        } else {
            self
        }
    }
}

private struct ZoomRoot: ViewModifier {
    @Namespace private var namespace
    @State private var zoom = CardZoom()

    func body(content: Content) -> some View {
        content.environment(\.zoomContext, ZoomContext(zoom: zoom, namespace: namespace))
    }
}

private struct ZoomPage: ViewModifier {
    @Environment(\.zoomContext) private var context

    func body(content: Content) -> some View {
        if let context {
            ZoomedPage(context: context, content: content)
        } else {
            content
        }
    }
}

private struct ZoomedPage<Content: View>: View {
    let context: ZoomContext
    let content: Content
    /// Geri dönüş de aynı karta olsun diye sayfa açılırken bir kez alınır.
    @State private var card: UUID?

    init(context: ZoomContext, content: Content) {
        self.context = context
        self.content = content
        _card = State(initialValue: context.zoom.source)
    }

    var body: some View {
        if #available(iOS 18, *), let card {
            content.navigationTransition(.zoom(sourceID: card, in: context.namespace))
        } else {
            content
        }
    }
}

/// Dokununca hafifçe küçülen, film sayfasına büyüyerek açılan kart.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Card(configuration: configuration) }

    private struct Card: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.zoomContext) private var context
        @State private var id = UUID()
        let configuration: Configuration

        var body: some View {
            configuration.label
                .zoomSource(id, context)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
                .opacity(configuration.isPressed ? 0.85 : 1)
                .animation(.spring(duration: 0.3, bounce: 0.35), value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { context?.zoom.touch(id) }
        }
    }
}
