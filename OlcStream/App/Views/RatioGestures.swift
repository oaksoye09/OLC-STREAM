import StreamCore
import SwiftUI
import UIKit

extension View {
    /// Çift dokunmak, iki parmakla dokunmak ya da iki parmağı açıp kapatmak görüntü oranını değiştirir, seçilenin adı ortada görünür.
    /// Tek dokunuşu dinleyen değiştiriciden önce yazılır, yoksa çift dokunuş ona iki tek dokunuş gibi gider.
    func changesRatioByTouch(isSystemPlayer: Bool = false) -> some View { modifier(RatioGestures(isSystemPlayer: isSystemPlayer)) }
}

extension PictureRatio {
    /// Bütün oynatıcıların yapabildikleri. iPhone'un kendi oynatıcısı ötekileri yapamaz.
    static let common: [PictureRatio] = [.automatic, .fit, .stretch]

    fileprivate var symbol: String? {
        switch self {
        case .automatic: "aspectratio"
        case .fit: "rectangle.inset.filled"
        case .stretch: "rectangle.arrowtriangle.2.outward"
        case .standard, .wide, .cinema: nil
        }
    }
}

/// Her basışta sıradaki orana geçer, simgesi seçili oranı gösterir.
struct RatioButton: View {
    var choices = PictureRatio.allCases
    /// Düğmeler gizlenmesin diye basıldığını bildirir.
    var pressed: () -> Void = {}
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.automatic

    var body: some View {
        Button {
            let index = choices.firstIndex(of: ratio) ?? -1
            ratio = choices[(index + 1) % choices.count]
            pressed()
        } label: {
            if let symbol = ratio.symbol {
                Image(systemName: symbol)
            } else {
                Text(ratio.name)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .overlay { RoundedRectangle(cornerRadius: 4).stroke(lineWidth: 1.5) }
            }
        }
        .frame(minWidth: 32, minHeight: 32)
        .contentShape(.rect)
        .accessibilityLabel(tr("Görüntü oranı"))
        .accessibilityValue(ratio.name)
    }
}

private struct RatioGestures: ViewModifier {
    let isSystemPlayer: Bool
    @AppStorage(PictureRatio.storageKey) private var ratio = PictureRatio.automatic
    @State private var shown: PictureRatio?
    @State private var changes = 0
    @State private var showings = 0

    func body(content: Content) -> some View {
        tappable(content)
            .overlay { TouchCatcher(catchesDoubleTap: isSystemPlayer, changed: change).allowsHitTesting(false).accessibilityHidden(true) }
            .overlay {
                if let shown {
                    Label(shown.name, systemImage: "aspectratio")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.black.opacity(0.65), in: .capsule)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
            .sensoryFeedback(.selection, trigger: changes)
            // Düğmeyle ya da ayarlardan değişince de adı görünür.
            .onChange(of: ratio) { show(ratio) }
            .task(id: showings) {
                guard shown != nil, (try? await Task.sleep(for: .seconds(1.2))) != nil else { return }
                withAnimation { shown = nil }
            }
    }

    /// iPhone'un oynatıcısı UIKit'tir, onda çift dokunuşu da tanıyıcı yakalar.
    @ViewBuilder
    private func tappable(_ content: Content) -> some View {
        if isSystemPlayer { content } else { content.onTapGesture(count: 2) { change(.next) } }
    }

    private func change(_ move: TouchCatcher.Move) {
        // Dokunmak bütün oranları sırayla gezer, parmakları açıp kapatmak yalnızca büyütüp küçültür.
        let choices = isSystemPlayer || move != .next ? PictureRatio.common : PictureRatio.allCases
        let index = choices.firstIndex(of: ratio)
        let next: PictureRatio =
            switch move {
            case .next: choices[((index ?? -1) + 1) % choices.count]
            case .open: choices[min((index ?? 0) + 1, choices.count - 1)]
            case .close: choices[max((index ?? 0) - 1, 0)]
            }
        ratio = next
        changes += 1
        // Son seçenekteyken oran değişmez, adı yine de görünür.
        show(next)
    }

    private func show(_ ratio: PictureRatio) {
        withAnimation(.easeOut(duration: 0.15)) { shown = ratio }
        showings += 1
    }
}

/// Dokunuşları kendisi almaz: sayfanın görünümüne tanıyıcılar ekler, düğmeler ve kaydırma eskisi gibi çalışır.
private struct TouchCatcher: UIViewRepresentable {
    enum Move { case next, open, close }

    let catchesDoubleTap: Bool
    let changed: (Move) -> Void

    func makeUIView(context: Context) -> CatcherView { CatcherView() }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.changed = changed
        view.doubleTap.isEnabled = catchesDoubleTap
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: ()) { view.detach() }
}

private final class CatcherView: UIView, UIGestureRecognizerDelegate {
    var changed: (TouchCatcher.Move) -> Void = { _ in }
    private lazy var tap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.numberOfTouchesRequired = 2
        return tap
    }()
    private(set) lazy var doubleTap: UITapGestureRecognizer = {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.numberOfTapsRequired = 2
        return tap
    }()
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))

    override func didMoveToWindow() {
        super.didMoveToWindow()
        detach()
        guard window != nil, let page = owner?.view else { return }
        for gesture in [tap, doubleTap, pinch] {
            gesture.cancelsTouchesInView = false
            gesture.delegate = self
            page.addGestureRecognizer(gesture)
        }
    }

    func detach() {
        for gesture in [tap, doubleTap, pinch] { gesture.view?.removeGestureRecognizer(gesture) }
    }

    /// Ayarlar gibi üstte açılan pencereler başka denetleyicidedir, oradaki dokunuşlar buraya gelmez.
    private var owner: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }

    @objc private func tapped() { changed(.next) }

    @objc private func pinched() {
        guard pinch.state == .ended else { return }
        // Küçük oynamalar sayılmaz.
        if pinch.scale > 1.1 { changed(.open) } else if pinch.scale < 0.9 { changed(.close) }
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        bounds.contains(gesture.location(in: self))
    }

    /// Oynatıcının düğmesine arka arkaya basmak oranı değiştirmez.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gesture === doubleTap else { return true }
        var view = touch.view
        while let current = view {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { !takesOver(gesture, other) }

    /// iPhone'un oynatıcısı aynı hareketlerle kendi tam ekranına geçer ya da görüntüyü keser. Burada oran değişir.
    private func takesOver(_ gesture: UIGestureRecognizer, _ other: UIGestureRecognizer) -> Bool {
        if gesture === pinch { return other is UIPinchGestureRecognizer }
        guard gesture === doubleTap, let other = other as? UITapGestureRecognizer else { return false }
        return other.numberOfTapsRequired == 2 && other !== doubleTap
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool { takesOver(gesture, other) }
}
