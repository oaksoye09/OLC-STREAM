import StreamCore
import SwiftUI

@main
struct OlcStreamApp: App {
    /// En başta durur: alttakiler kurulurken yazılar seçili dilde olmalı.
    private let language: Void = LanguageChoice.start()
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: AppModel
    @State private var weather = WeatherModel(http: URLSessionFetcher())
    @State private var autoBackup = AutoBackup(secrets: DeviceSecretStore(files: .live))
    @State private var radio = RadioPlayer.shared
    @State private var notifier = Notifier()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        ThemePaint.start()
        SecureDNS.apply()
        PictureCache.apply()
        let model = AppModel.live()
        _model = State(initialValue: model)
        RadioPlayer.shared.accountStations = { await model.radioStations() }
        CardDuration.splitOldChoice()
        MainTab.addSportsOnce()
        // Widget uygulamayı ekrana getirmeden başlatabilir, düğmenin durumu yine de okunabilsin.
        RadioRemote.willStart = { RadioPlayer.shared.prepareSleep($0) }
        RadioRemote.toggle = {
            WidgetUpdates.shared.start()
            await RadioPlayer.shared.toggleFromWidget($0)
        }
        RadioRemote.toggleTour = {
            WidgetUpdates.shared.start()
            await RadioPlayer.shared.toggle($0)
        }
        RadioRemote.pin = {
            WidgetUpdates.shared.start()
            await RadioPlayer.shared.togglePin(tour: $0)
        }
        RadioRemote.skip = { step, tour, station in
            WidgetUpdates.shared.start()
            await RadioPlayer.shared.skip(step, tour: tour, station: station)
        }
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let screen = Demo.requestedScreen {
                DemoRoot(screen: screen).modifier(AppStyle()).environment(autoBackup).environment(radio).environment(notifier)
            } else {
                root
            }
            #else
            root
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await AppColor.applyIcon() } }
            guard phase == .background else { return }
            AppColor.shuffleIcon()
            autoBackup.runInBackground(model)
            PCloudBackup.shared.runInBackground(model)
            notifier.planRefresh()
        }
        .backgroundTask(.appRefresh(Notifier.refreshTask)) {
            await AppColor.shuffleIconInBackground()
            await notifier.refreshInBackground(model)
        }
    }

    @ViewBuilder private var root: some View {
        if model.isChildMode {
            childRoot
        } else if Profiles.shared.isAsking {
            ProfileChooser().modifier(AppStyle()).environment(model)
        } else {
            fullRoot
        }
    }

    private var childRoot: some View {
        ChildModeView().modifier(LanguageRefresh()).modifier(FloatingGuard()).modifier(AppStyle()).environment(model).environment(weather)
            .environment(autoBackup).environment(radio).environment(notifier)
    }

    private var fullRoot: some View {
        RootView().modifier(LanguageRefresh()).modifier(FloatingGuard()).modifier(NewContentNotice()).modifier(LinkedContent()).modifier(OpenedBackup())
                .showsDownloadFailure().modifier(WidgetContent()).modifier(AccountSyncing()).modifier(OpeningScene()).modifier(AppStyle()).environment(model).environment(weather).environment(autoBackup).environment(radio)
            .environment(notifier)
            .task(id: model.lastRefresh) {
                // Yenileme bütün hesaplardan gelene kadar beklenir.
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { await notifier.check(model) }
            }
    }
}
