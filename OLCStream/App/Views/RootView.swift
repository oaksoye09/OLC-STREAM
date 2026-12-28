import StreamCore
import SwiftUI

struct RootView: View {
    enum Tab: Hashable {
        case home
        case library(MediaKind)
        case free
    }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State var tab = Self.first
    @State private var links = AppLinks.shared

    /// "Canlı TV açılışı" ayarı seçiliyse uygulama doğrudan Canlı'da açılır.
    private static var first: Tab {
        let opening = UserDefaults.standard.string(forKey: LiveSettings.opening).flatMap(LiveOpening.init)
        return (opening ?? .home) == .home ? .home : .library(.live)
    }

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("Ana sayfa", systemImage: "house") }
                .tag(Tab.home)
            ForEach(MediaKind.allCases, id: \.self) { kind in
                LibraryView(kind: kind)
                    .tabItem { Label(kind.title, systemImage: kind.symbol) }
                    .tag(Tab.library(kind))
            }
            DiscoverView()
                .tabItem { Label("Keşfet", systemImage: "sparkles.tv") }
                .tag(Tab.free)
        }
        .shrinkingTabBar()
        .cardZoomRoot()
        .onChange(of: links.requestedTab, initial: true) { _, requested in
            guard let requested else { return }
            tab = .library(requested)
            links.requestedTab = nil
        }
        .task(id: scenePhase) {
            // Uygulama uzun süre açık kalırsa da listeler eskimez.
            while scenePhase == .active, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10 * 60))
                if !Task.isCancelled { await model.refreshIfStale(minimum: 60 * 60) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refreshIfStale() } }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await NewFilms.shared.refresh() }
        }
    }
}

extension MediaKind {
    var title: String {
        switch self {
        case .live: "Canlı"
        case .movie: "Film"
        case .series: "Dizi"
        }
    }

    var symbol: String {
        switch self {
        case .live: "tv"
        case .movie: "film"
        case .series: "rectangle.stack"
        }
    }
}
