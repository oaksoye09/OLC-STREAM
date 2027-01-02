import StreamCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State var tab = Self.first
    @AppStorage(MainTab.storageKey) private var savedTabs = ""
    @State private var links = AppLinks.shared
    /// Keşfet, sekme çubuğunda yokken ayrı pencerede açılır.
    @State private var showsDiscover = false
    @State private var showsCameras = false
    @State private var showsWeather = false

    /// "Canlı TV açılışı" ayarı seçiliyse uygulama doğrudan Canlı'da açılır.
    private static var first: MainTab {
        let opening = UserDefaults.standard.string(forKey: LiveSettings.opening).flatMap(LiveOpening.init)
        return (opening ?? .home) == .home ? .home : .live
    }

    /// Sade ana sayfada alt çubuk yoktur.
    @AppStorage(HomeRow.simpleKey) private var isSimple = false

    private func silenceRadio() {
        guard RadioPlayer.shared.isOn, !UserDefaults.standard.bool(forKey: RadioPlayer.everywhereKey) else { return }
        RadioPlayer.shared.stop()
    }

    var body: some View {
        let tabs = MainTab.visible(from: savedTabs, selected: tab)
        Group {
            if tabs.count > MainTab.systemLimit || isSimple {
                WideTabView(selection: $tab, tabs: tabs, isSimple: isSimple) { page($0) }
            } else {
                TabView(selection: $tab) {
                    ForEach(tabs) { tab in
                        page(tab)
                            .tabItem { Label(tab.title, systemImage: tab.symbol) }
                            .tag(tab)
                    }
                }
                .shrinkingTabBar()
            }
        }
        // Öteki sekmelerin kartları kendi sesini açar, radyo altta kalmaz.
        .onChange(of: tab) { _, new in
            if new != .radio { silenceRadio() }
        }
        .onChange(of: showsCameras) { if showsCameras { silenceRadio() } }
        .onChange(of: showsDiscover) { if showsDiscover { silenceRadio() } }
        .modifier(NameEditing(target: Bindable(NameRequests.shared).target))
        .weatherAboveBars()
        .measuresScreen()
        .cardZoomRoot()
        .onChange(of: links.requestedTab, initial: true) { _, requested in
            guard let requested else { return }
            tab = MainTab(requested)
            showsDiscover = false
            links.requestedTab = nil
        }
        .onChange(of: links.requestsDiscover, initial: true) { _, isRequested in
            guard isRequested else { return }
            links.requestsDiscover = false
            if tabs.contains(.discover) { tab = .discover } else { showsDiscover = true }
        }
        .onChange(of: links.requestsCameras, initial: true) { _, isRequested in
            guard isRequested else { return }
            links.requestsCameras = false
            if tabs.contains(.cameras) { tab = .cameras } else { showsCameras = true }
        }
        .onChange(of: links.requestsSports, initial: true) { _, isRequested in
            guard isRequested else { return }
            links.requestsSports = false
            showsDiscover = false
            showsCameras = false
            tab = .sports
        }
        // Radyo ayrı pencerede değil sekmesinde açılır, alttaki sayfanın yayını onunla birlikte çalmaz.
        .onChange(of: links.requestsRadio, initial: true) { _, isRequested in
            guard isRequested else { return }
            links.requestsRadio = false
            showsDiscover = false
            showsCameras = false
            showsWeather = false
            tab = .radio
        }
        .onChange(of: links.requestsWeather, initial: true) { _, isRequested in
            guard isRequested else { return }
            links.requestsWeather = false
            let isCovered = showsDiscover || showsCameras
            showsDiscover = false
            showsCameras = false
            Task {
                // Açık pencere kapanmadan yenisi açılamaz.
                if isCovered { try? await Task.sleep(for: .seconds(0.7)) }
                showsWeather = true
            }
        }
        .environment(\.isTabVisible, !showsDiscover && !showsCameras && !showsWeather && links.destination == nil)
        .fullScreenCover(isPresented: $showsWeather) { WeatherView() }
        .fullScreenCover(isPresented: $showsCameras) { DiscoverView(showsOnlyCameras: true, isWindow: true) }
        .fullScreenCover(isPresented: $showsDiscover) { DiscoverView(isWindow: true) }
        .task(id: scenePhase) {
            // Uygulama uzun süre açık kalırsa da listeler eskimez.
            while scenePhase == .active, !Task.isCancelled {
                model.dropOldRecents()
                try? await Task.sleep(for: .seconds(10 * 60))
                if !Task.isCancelled { await model.refreshIfStale(minimum: 60 * 60) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.refreshIfStale() }
            TraktAccount.shared.sendWaiting()
            // Widget'ın açtığı radyo da öteki sekmelerde susar. Widget'a dokunulduysa önce Radyo sekmesi açılır.
            Task {
                try? await Task.sleep(for: .seconds(1))
                if tab != .radio, scenePhase == .active { silenceRadio() }
            }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await NewFilms.shared.refresh() }
        }
    }
}

extension RootView {
    @ViewBuilder
    private func page(_ tab: MainTab) -> some View {
        switch tab {
        case .home: HomeView().safeAreaInset(edge: .bottom) { RadioBar() }
        case .live: LibraryView(kind: .live).safeAreaInset(edge: .bottom) { RadioBar() }
        case .movie: LibraryView(kind: .movie).safeAreaInset(edge: .bottom) { RadioBar() }
        case .series: LibraryView(kind: .series).safeAreaInset(edge: .bottom) { RadioBar() }
        case .radio: NavigationStack { RadioView().mediaDestinations() }
        case .cameras: DiscoverView(showsOnlyCameras: true)
        case .discover: DiscoverView()
        case .sports: SportsView()
        }
    }
}

extension MediaKind {
    var title: String {
        switch self {
        case .live: tr("Canlı")
        case .movie: tr("Film")
        case .series: tr("Dizi")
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
