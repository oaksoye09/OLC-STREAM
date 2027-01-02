import StreamCore
import SwiftUI

extension EnvironmentValues {
    /// Sayfanın sekmesi şu an ekranda mı. Kendi çubuğumuzda gizli sekmeler bellekte açık kalır.
    @Entry var isTabVisible = true
}

/// iPhone'un çubuğu beşten fazla sekmeyi "Daha Fazla"ya koyar. Altı ve yedi sekme bu çubukla yan yana durur.
struct WideTabView<Page: View>: View {
    @Binding var selection: MainTab
    let tabs: [MainTab]
    /// Çubuk yerine yalnızca ana sayfaya dönüş düğmesi.
    var isSimple = false
    /// Üstünde ayrı pencere açıkken yanlıştır, sekmedeki ön izleme susar.
    @Environment(\.isTabVisible) private var isUncovered
    @ViewBuilder let page: (MainTab) -> Page
    /// Bir kez açılan sekme, dönünce kaldığı yerde olsun diye açık tutulur.
    @State private var opened: Set<MainTab> = []
    /// Açık sekmenin düğmesine kaç kez yeniden basıldığı. Değişince o sekme baş sayfasına döner.
    @State private var returns: [MainTab: Int] = [:]

    private static var barHeight: CGFloat { 62 }

    var body: some View {
        ZStack {
            ForEach(tabs.filter { opened.contains($0) || $0 == selection }) { tab in
                let isSelected = tab == selection
                BarInset(height: isSimple && tab == .home ? 0 : Self.barHeight, isSelected: isSelected, returns: returns[tab, default: 0], page: page(tab))
                    .ignoresSafeArea()
                    .environment(\.isTabVisible, isSelected && isUncovered)
                    .opacity(isSelected ? 1 : 0)
                    .allowsHitTesting(isSelected)
                    .accessibilityHidden(!isSelected)
                    .zIndex(isSelected ? 1 : 0)
            }
        }
        .overlay(alignment: .bottom) {
            UnlessPlaying { Group { if isSimple { homeButton } else { bar } }.ignoresSafeArea(.keyboard) }
        }
        .onChange(of: selection, initial: true) { _, tab in opened.insert(tab) }
        .sensoryFeedback(.selection, trigger: selection)
        .sensoryFeedback(.selection, trigger: returns)
    }

    @ViewBuilder
    private var homeButton: some View {
        if selection != .home {
            Button { selection = .home } label: {
                Image(systemName: "house.fill").font(.system(size: 20)).frame(width: 52, height: 52).contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glass(in: .circle, isInteractive: true)
            .padding(.leading, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(tr("Ana sayfa"))
        }
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let isSelected = tab == selection
                Button { if isSelected { returns[tab, default: 0] += 1 } else { selection = tab } } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .symbolVariant(isSelected ? .fill : .none)
                            .font(.system(size: 20))
                            .frame(height: 24)
                        Text(tab.title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background { if isSelected { Capsule().fill(.primary.opacity(0.1)) } }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityIdentifier("sekme-\(tab.title)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .glass(in: .capsule)
        .padding(.horizontal, 12)
    }
}

/// Oynatıcı ekranı kaplayınca kalkan çubuk. Oynatıcıya yalnızca bu bakar, yoksa her geçişte bütün sekmeler yenilenirdi.
private struct UnlessPlaying<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if PlayerPresence.shared.openPlayers == 0 { content }
    }
}

/// `NavigationStack` kendi UIKit denetleyicisinde çizilir ve `safeAreaPadding`'i içeri geçirmez.
/// Boşluk denetleyiciye verilince listeler, arama alanı ve radyo çubuğu alt çubuğun üstünde kalır.
private struct BarInset<Page: View>: UIViewControllerRepresentable {
    let height: CGFloat
    let isSelected: Bool
    let returns: Int
    let page: Page

    /// Çubuğun boşluğunu sayfayı yenilemeden açıp kapatır. Gizli sekmelerin boşluğu, onlara geçilince düzelir.
    @MainActor
    final class Coordinator {
        var returns: Int
        var isSelected = false
        /// Sade ana sayfa açılıp kapanınca değişir.
        var height: CGFloat
        private var showsBar = true
        private weak var controller: UIViewController?

        init(returns: Int, height: CGFloat) {
            self.returns = returns
            self.height = height
        }

        func follow(_ controller: UIViewController) {
            self.controller = controller
            controller.additionalSafeAreaInsets.bottom = height
            watch()
        }

        private func watch() {
            showsBar = withObservationTracking {
                PlayerPresence.shared.openPlayers == 0
            } onChange: { [weak self] in
                // Haber değişiklikten hemen önce gelir.
                Task { @MainActor [weak self] in self?.watch() }
            }
            fit()
        }

        func fit() {
            let bottom = showsBar ? height : 0
            guard isSelected, let controller, controller.additionalSafeAreaInsets.bottom != bottom else { return }
            controller.additionalSafeAreaInsets.bottom = bottom
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(returns: returns, height: height) }

    func makeUIViewController(context: Context) -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: content(context))
        controller.view.backgroundColor = .clear
        context.coordinator.isSelected = isSelected
        context.coordinator.follow(controller)
        return controller
    }

    func updateUIViewController(_ controller: UIHostingController<AnyView>, context: Context) {
        // Kapalı duran sekmeler geçişte yenilenmez, yoksa her dokunuşta açılmış bütün sayfalar baştan kurulur.
        // Bu arada değişen görünüm ayarları, sekmeye geçilince gelir.
        if isSelected || context.coordinator.isSelected { controller.rootView = content(context) }
        context.coordinator.isSelected = isSelected
        context.coordinator.height = height
        context.coordinator.fit()
        guard context.coordinator.returns != returns else { return }
        context.coordinator.returns = returns
        // Sayfa çizimi bitmeden gezinme değiştirilmez.
        Task { Self.returnToStart(controller) }
    }

    /// iPhone'un kendi çubuğundaki gibi: içerideki sayfalar kapanır, zaten baş sayfadaysa en üste kayar.
    private static func returnToStart(_ controller: UIViewController) {
        guard let navigation = navigation(in: controller) else { return }
        if navigation.viewControllers.count > 1 {
            navigation.popToRootViewController(animated: true)
        } else if let list = verticalList(in: navigation.view) {
            list.setContentOffset(CGPoint(x: list.contentOffset.x, y: -list.adjustedContentInset.top), animated: true)
        }
    }

    private static func navigation(in controller: UIViewController) -> UINavigationController? {
        if let found = controller as? UINavigationController { return found }
        for child in controller.children {
            if let found = navigation(in: child) { return found }
        }
        return nil
    }

    /// Yana kayan sıraların boyu içeriğiyle aynıdır, onlar atlanır.
    private static func verticalList(in view: UIView) -> UIScrollView? {
        var waiting = [view]
        while !waiting.isEmpty {
            let next = waiting.removeFirst()
            if let list = next as? UIScrollView, !list.isHidden, list.contentSize.height > list.bounds.height { return list }
            waiting += next.subviews
        }
        return nil
    }

    /// Yeni denetleyici ortamı kendiliğinden almaz.
    private func content(_ context: Context) -> AnyView {
        AnyView(page.environment(\.self, context.environment))
    }
}
