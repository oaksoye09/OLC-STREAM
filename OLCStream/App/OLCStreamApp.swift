import StreamCore
import SwiftUI

@main
struct OLCStreamApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.live()
    @State private var weather = WeatherModel(http: URLSessionFetcher())
    @State private var autoBackup = AutoBackup(secrets: DeviceSecretStore(files: .live))
    @State private var radio = RadioPlayer.shared
    @State private var notifier = Notifier()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        SecureDNS.apply()
        CardDuration.dropOldChoice()
        // Widget uygulamayı ekrana getirmeden başlatabilir, düğmenin durumu yine de okunabilsin.
        RadioRemote.toggle = {
            WidgetUpdates.shared.start()
            await RadioPlayer.shared.toggleFromWidget($0)
        }
        RadioRemote.toggleTour = {
            WidgetUpdates.shared.start()
            WidgetUpdates.shared.tourChanged($0)
            await RadioPlayer.shared.toggle($0)
        }
        RadioRemote.changeTour = {
            WidgetUpdates.shared.start()
            WidgetUpdates.shared.tourChanged($0)
            await RadioPlayer.shared.change($0)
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
            notifier.planRefresh()
        }
        .backgroundTask(.appRefresh(Notifier.refreshTask)) {
            await notifier.refreshInBackground(model)
        }
    }

    private var root: some View {
        RootView().modifier(FloatingGuard()).modifier(NewContentNotice()).modifier(LinkedContent()).modifier(OpenedBackup()).modifier(WidgetContent()).modifier(AccountSyncing()).modifier(OpeningScene()).modifier(AppStyle()).environment(model).environment(weather).environment(autoBackup).environment(radio)
            .environment(notifier)
            .task(id: model.lastRefresh) {
                // Yenileme bütün hesaplardan gelene kadar beklenir.
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { await notifier.check(model) }
            }
    }
}
