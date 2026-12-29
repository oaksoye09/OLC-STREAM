import XCTest

/// Kurulu uygulamada menüleri açar, görüntüsünü alır ve satırların dokunulabildiğine bakar.
final class MenuTestleri: XCTestCase {
    private let folder = ProcessInfo.processInfo.environment["GORUNTU"] ?? NSTemporaryDirectory()

    @MainActor
    private func open(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.oaksoye09.OlcStream")
        app.launchArguments = ["-ekran", screen]
        app.launch()
        return app
    }

    @MainActor
    private func save(_ name: String, _ app: XCUIApplication) {
        sleep(2)
        let url = URL(fileURLWithPath: folder)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url.appending(path: "\(name).png"))
        let rows = app.buttons.allElementsBoundByIndex.map { "\($0.label) | \($0.isEnabled ? "açık" : "SİLİK")" }
        try? rows.joined(separator: "\n").write(to: url.appending(path: "\(name).txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    func testSaatMenusu() {
        let app = open("ana")
        let button = app.buttons["Geçiş süresi"].firstMatch
        XCTAssert(button.waitForExistence(timeout: 30))
        button.tap()
        let sound = app.buttons["Ses sürsün"].firstMatch
        XCTAssert(sound.waitForExistence(timeout: 10))
        save("menu-saat", app)
        XCTAssert(sound.isEnabled)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Geçiş süresi:'")).firstMatch.tap()
        let ten = app.buttons["10 saniye"].firstMatch
        XCTAssert(ten.waitForExistence(timeout: 10))
        save("menu-sureler", app)
        XCTAssert(ten.isEnabled)
    }

    /// Açılan sayfanın üst tuşları saat ve şebekenin üstüne kaymamalıdır.
    @MainActor
    func testTaraBasligi() {
        let app = open("kamera-sekme")
        let scan = app.buttons["Tara"].firstMatch
        XCTAssert(scan.waitForExistence(timeout: 30))
        scan.tap()
        let bar = app.navigationBars["Tara"].firstMatch
        XCTAssert(bar.waitForExistence(timeout: 15))
        save("tara-baslik", app)
        XCTAssertGreaterThan(bar.frame.minY, 40)
        XCTAssertFalse(app.staticTexts["Hazırlanıyor"].exists)
        bar.buttons.firstMatch.tap()
        XCTAssert(scan.waitForExistence(timeout: 15))
        save("tara-donus", app)
    }

    /// Yatayda üst tuşlar kendiliğinden gizlenmeli, dokununca geri gelmelidir.
    @MainActor
    private func checkLandscape(_ engine: String) {
        let app = XCUIApplication(bundleIdentifier: "com.oaksoye09.OlcStream")
        // Varsayılan 2 saniyede tuşlar, deneme onlara bakamadan yeniden gizlenebiliyor.
        app.launchArguments = ["-ekran", "oynat", "-oynatici", engine, "-bilgiSuresi", "<integer>8</integer>"]
        app.launch()
        let settings = app.buttons["Ayarlar"].firstMatch
        XCTAssert(settings.waitForExistence(timeout: 30))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(12)
        save("yatay-\(engine)", app)
        XCTAssertFalse(settings.isHittable)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)).tap()
        XCTAssert(settings.waitForExistence(timeout: 5))
        save("yatay-\(engine)-tuslar", app)
    }

    @MainActor
    func testYatayGomulu() { checkLandscape("vlc") }

    @MainActor
    func testYataySistem() { checkLandscape("system") }

    /// Telefon yan çevrilince kanalın görüntüsü ekranı kaplar, altındaki liste kalkar.
    @MainActor
    func testYatayKanal() {
        let app = open("kanal")
        let menu = app.buttons["Kalite, kaynak ve oynatıcı"].firstMatch
        XCTAssert(menu.waitForExistence(timeout: 30))
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(3)
        save("yatay-kanal", app)
        XCTAssertFalse(app.navigationBars.firstMatch.isHittable)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Örnek Kanal 1'")).firstMatch.isHittable)
    }

    /// Canlı > Spor > kategori aynı sayfada açılır, oradan açılan kanal yatayda bütün ekranı kaplar.
    @MainActor
    func testGruptanKanal() {
        let app = open("canli")
        let group = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Spor,'")).firstMatch
        XCTAssert(group.waitForExistence(timeout: 30))
        // Üstteki sıralar sonradan gelip satırı kaydırır, erken dokunuş kanal kartına denk gelir.
        sleep(8)
        // Hızlı kaydırma satırı atlayıp geçer, kısa ve yavaş sürüklenir.
        for _ in 0..<16 where !group.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.45)))
        }
        save("grup-satiri", app)
        group.tap()
        let category = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'bein'")).firstMatch
        XCTAssert(category.waitForExistence(timeout: 10))
        // Sayfaya girince ilk kanal listenin üstünde kendiliğinden açılır.
        XCTAssert(app.buttons["Kalite, kaynak ve oynatıcı"].firstMatch.waitForExistence(timeout: 15))
        save("grup", app)
        category.tap()
        save("grup-acik", app)
        let channels = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Örnek Kanal'")).allElementsBoundByIndex
        channels.last { $0.isHittable }?.tap()
        XCTAssert(app.buttons["Kalite, kaynak ve oynatıcı"].firstMatch.waitForExistence(timeout: 15))
        save("grup-kanal", app)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        save("yatay-grup-kanal", app)
        XCTAssertFalse(app.navigationBars.firstMatch.isHittable)
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        XCTAssert(category.waitForExistence(timeout: 10))
        save("grup-donus", app)
    }

    @MainActor
    func testPlatformlar() {
        let app = open("ana")
        let platform = app.buttons["Netflix"].firstMatch
        XCTAssert(platform.waitForExistence(timeout: 30))
        for _ in 0..<5 where !platform.isHittable { app.swipeUp() }
        save("platformlar", app)
        platform.tap()
        XCTAssert(app.buttons["Filmler"].firstMatch.waitForExistence(timeout: 10))
        save("platform", app)
    }

    @MainActor
    func testNeIzlesem() {
        let app = open("ana")
        let button = app.buttons["Ne izlesem?"].firstMatch
        XCTAssert(button.waitForExistence(timeout: 30))
        button.tap()
        XCTAssert(app.buttons["Korku"].firstMatch.waitForExistence(timeout: 15))
        save("ne-izlesem", app)
    }

    @MainActor
    func testKanalMenusu() {
        let app = open("kanal")
        let button = app.buttons["Kalite, kaynak ve oynatıcı"].firstMatch
        XCTAssert(button.waitForExistence(timeout: 30))
        button.tap()
        let engine = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Oynatıcı'")).firstMatch
        XCTAssert(engine.waitForExistence(timeout: 10))
        save("menu-kanal", app)
        engine.tap()
        save("menu-oynatici", app)
    }
}
