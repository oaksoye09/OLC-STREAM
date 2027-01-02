import XCTest

/// Kurulu uygulamada menüleri açar, görüntüsünü alır ve satırların dokunulabildiğine bakar.
final class MenuTestleri: XCTestCase {
    private let folder = ProcessInfo.processInfo.environment["GORUNTU"] ?? NSTemporaryDirectory()

    @MainActor
    private func open(_ screen: String) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: "com.olcayaksoy01.OlcStream")
        app.launchArguments = ["-uygulamaDili", "tr", "-AppleLanguages", "(tr)", "-ekran", screen]
        app.launch()
        return app
    }

    @MainActor
    private func save(_ name: String, _ app: XCUIApplication) {
        sleep(2)
        let url = URL(fileURLWithPath: folder)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url.appending(path: "\(name).png"))
        // Kartlar kendiliğinden ilerlerken düğmeler tek tek okunursa arada kaybolanı denemeyi düşürür.
        let rows = (try? app.snapshot()).map(buttons) ?? []
        try? rows.joined(separator: "\n").write(to: url.appending(path: "\(name).txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    private func buttons(in element: any XCUIElementSnapshot) -> [String] {
        let own = element.elementType == .button ? ["\(element.label) | \(element.isEnabled ? "açık" : "SİLİK")"] : []
        return own + element.children.flatMap(buttons)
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
    func testSayfaBasligi() {
        let app = open("ana")
        let calendar = app.buttons["Takvim"].firstMatch
        XCTAssert(calendar.waitForExistence(timeout: 30))
        calendar.tap()
        let bar = app.navigationBars["Takvim"].firstMatch
        XCTAssert(bar.waitForExistence(timeout: 15))
        save("takvim-baslik", app)
        XCTAssertGreaterThan(bar.frame.minY, 40)
        bar.buttons.firstMatch.tap()
        XCTAssert(calendar.waitForExistence(timeout: 15))
    }

    /// Yatayda üst tuşlar kendiliğinden gizlenmeli, dokununca geri gelmelidir.
    @MainActor
    private func checkLandscape(_ engine: String) {
        let app = XCUIApplication(bundleIdentifier: "com.olcayaksoy01.OlcStream")
        // Varsayılan 2 saniyede tuşlar, deneme onlara bakamadan yeniden gizlenebiliyor.
        app.launchArguments = ["-uygulamaDili", "tr", "-AppleLanguages", "(tr)", "-ekran", "oynat", "-oynatici", engine, "-bilgiSuresi", "<integer>8</integer>"]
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

    /// Canlı'da kategoriler yana kayar, seçilenin kanalları aynı sayfada listelenir, kanal yatayda bütün ekranı kaplar.
    @MainActor
    func testGruptanKanal() {
        let app = open("canli")
        let player = app.buttons["Kalite, kaynak ve oynatıcı"].firstMatch
        XCTAssert(player.waitForExistence(timeout: 30))
        let group = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Spor,'")).firstMatch
        XCTAssert(group.waitForExistence(timeout: 10))
        sleep(5)
        save("kategoriler-yana", app)
        // Kategori sırası aşağı çekilince yerinden oynamaz, listeyi de yenilemez.
        let place = group.frame.minY
        let hold = group.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        hold.press(forDuration: 0.05, thenDragTo: hold.withOffset(CGVector(dx: 0, dy: 160)))
        save("kategoriler-cekince", app)
        XCTAssert(group.isHittable)
        XCTAssertEqual(group.frame.minY, place, accuracy: 1)
        group.tap()
        save("grup", app)
        let channels = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Örnek Kanal'")).allElementsBoundByIndex
        channels.last { $0.isHittable }?.tap()
        XCTAssert(player.waitForExistence(timeout: 15))
        save("grup-kanal", app)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        save("yatay-grup-kanal", app)
        XCTAssertFalse(app.navigationBars.firstMatch.isHittable)
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        XCTAssert(group.waitForExistence(timeout: 10))
        save("grup-donus", app)
    }

    /// Dikeyde tam ekrana geçiş ve dönüş: liste kaybolur, dönünce aynı yerinde ve dokunulabilir durur.
    @MainActor
    func testDikeyTamEkran() {
        let app = XCUIApplication(bundleIdentifier: "com.olcayaksoy01.OlcStream")
        app.launchArguments = ["-uygulamaDili", "tr", "-AppleLanguages", "(tr)", "-ekran", "canli", "-bilgiSuresi", "<integer>30</integer>"]
        app.launch()
        let enter = app.buttons["Tam ekran"].firstMatch
        XCTAssert(enter.waitForExistence(timeout: 30))
        let group = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Spor,'")).firstMatch
        XCTAssert(group.waitForExistence(timeout: 10))
        sleep(3)
        save("dikey-once", app)
        let place = group.frame
        enter.tap()
        let leave = app.buttons["Tam ekrandan çık"].firstMatch
        XCTAssert(leave.waitForExistence(timeout: 10))
        save("dikey-tam", app)
        XCTAssertFalse(group.isHittable)
        leave.tap()
        XCTAssert(enter.waitForExistence(timeout: 10))
        save("dikey-donus", app)
        XCTAssert(group.isHittable)
        XCTAssertEqual(group.frame.minY, place.minY, accuracy: 1)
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
        // Açık sekmeye yeniden basınca baş sayfaya, bir daha basınca en üste döner.
        let home = app.buttons["Ana sayfa"].firstMatch
        home.tap()
        XCTAssert(platform.waitForExistence(timeout: 10))
        sleep(1)
        home.tap()
        sleep(2)
        save("ana-basa-donus", app)
    }

    /// Sekmeler art arda hızla gezilince her sayfa yerine gelir, dönülen sekme de çalışır.
    @MainActor
    func testHizliSekmeler() {
        let app = open("ana")
        XCTAssert(app.buttons["Ana sayfa"].firstMatch.waitForExistence(timeout: 30))
        for _ in 0..<2 {
            for name in ["Film", "Dizi", "Radyo", "Kamera", "Spor", "Canlı", "Ana sayfa"] {
                let tab = app.buttons["sekme-\(name)"].firstMatch
                XCTAssert(tab.waitForExistence(timeout: 10), name)
                tab.tap()
                XCTAssert(tab.isSelected, name)
            }
        }
        save("sekmeler-ana", app)
        app.buttons["sekme-Spor"].firstMatch.tap()
        XCTAssert(app.staticTexts["Favori takımlar"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["sekme-Film"].firstMatch.tap()
        save("sekmeler-film", app)
        app.buttons["sekme-Ana sayfa"].firstMatch.tap()
        XCTAssert(app.buttons["Netflix"].firstMatch.waitForExistence(timeout: 10))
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
        // Görüntünün üstündeki düğmeler gizlenince ayarlar açık kalır.
        sleep(8)
        XCTAssert(engine.isHittable)
        engine.tap()
        save("menu-oynatici", app)
    }

    /// Hava widget'ı ana ekrana eklenir. Gri kalıp kalmadığı görüntüden anlaşılır.
    @MainActor
    /// Uygulamanın widget ekleme sayfasını açar.
    private func openGallery() -> XCUIApplication {
        let app = open("ana")
        sleep(8)
        app.terminate()
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.press(.home)
        sleep(2)
        home.swipeLeft()
        sleep(1)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65)).press(forDuration: 2.5)
        save("widget-1-duzen", home)
        let edit = home.buttons["Edit"].firstMatch
        XCTAssert(edit.waitForExistence(timeout: 10))
        edit.tap()
        home.buttons["Add Widget"].firstMatch.tap()
        let search = home.searchFields.firstMatch
        XCTAssert(search.waitForExistence(timeout: 20))
        search.tap()
        search.typeText("Olc Stream")
        sleep(3)
        save("widget-2-arama", home)
        let found = home.cells.matching(NSPredicate(format: "label CONTAINS 'Olc Stream'")).firstMatch
        (found.waitForExistence(timeout: 5) ? found : home.staticTexts["Olc Stream"].firstMatch).tap()
        return home
    }

    /// Açık sayfadaki widget'ı ana ekrana ekler ve dolması için bekler.
    private func add(_ name: String, in home: XCUIApplication) {
        home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch.tap()
        sleep(3)
        XCUIDevice.shared.press(.home)
        // Konum sorusu açıkken widget beklemede kalabilir.
        let allow = home.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 6) { allow.tap() }
        // Widget'a tanınan süre 18 saniyedir.
        sleep(40)
        save(name, home)
    }

    func testWidget() {
        let home = openGallery()
        sleep(20)
        save("widget-3-galeri", home)
        add("widget-4-ana-ekran", in: home)
    }

    /// Ekleme sayfasındaki bütün widget'lar sırayla; sonda ayarsız olan eklenir.
    func testWidgetGallery() {
        let home = openGallery()
        sleep(20)
        for page in 0..<60 {
            sleep(2)
            save(String(format: "galeri-%02d", page), home)
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.6)))
        }
        add("galeri-son-ana-ekran", in: home)
    }
}
