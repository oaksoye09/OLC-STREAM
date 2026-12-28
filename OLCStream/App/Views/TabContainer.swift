import SwiftUI

extension EnvironmentValues {
    /// Sayfanın sekmesi şu an ekranda mı. Kendi çubuğumuzda gizli sekmeler bellekte açık kalır.
    @Entry var isTabVisible = true
}

/// iPhone'un çubuğu beşten fazla sekmeyi "Daha Fazla"ya koyar. Altı ve yedi sekme bu çubukla yan yana durur.
struct WideTabView<Page: View>: View {
    @Binding var selection: MainTab
    let tabs: [MainTab]
    @ViewBuilder let page: (MainTab) -> Page
    /// Bir kez açılan sekme, dönünce kaldığı yerde olsun diye açık tutulur.
    @State private var opened: Set<MainTab> = []
    @State private var presence = PlayerPresence.shared

    private static var barHeight: CGFloat { 62 }

    var body: some View {
        let showsBar = presence.openPlayers == 0
        ZStack {
            ForEach(tabs.filter { opened.contains($0) || $0 == selection }) { tab in
                let isSelected = tab == selection
                page(tab)
                    .safeAreaPadding(.bottom, showsBar ? Self.barHeight : 0)
                    .environment(\.isTabVisible, isSelected)
                    .opacity(isSelected ? 1 : 0)
                    .allowsHitTesting(isSelected)
                    .accessibilityHidden(!isSelected)
                    .zIndex(isSelected ? 1 : 0)
            }
        }
        .overlay(alignment: .bottom) {
            if showsBar { bar.ignoresSafeArea(.keyboard) }
        }
        .onChange(of: selection, initial: true) { _, tab in opened.insert(tab) }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let isSelected = tab == selection
                Button { selection = tab } label: {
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
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .glass(in: .capsule)
        .padding(.horizontal, 12)
    }
}
