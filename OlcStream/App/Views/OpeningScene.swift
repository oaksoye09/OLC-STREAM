import StreamCore
import SwiftUI

/// Uygulama açılırken görünen kısa sahne: televizyondaki simgeden geriye çekilince başındaki aile görünür. Dokununca hemen kapanır.
struct OpeningScene: ViewModifier {
    static let enabledKey = "acilisAnimasyonu"
    private static let duration = 3.4
    /// Televizyonda her açılışta yeni eklenen başka bir film oynar. Hazır film yoksa sıradaki çizim gelir.
    private static let programme: FamilyScene.Programme = {
        if newFilm != nil { return .newFilm }
        let key = "acilisYayini"
        let all = FamilyScene.Programme.allCases.filter { $0 != .newFilm }
        let index = UserDefaults.standard.integer(forKey: key) % all.count
        UserDefaults.standard.set((index + 1) % all.count, forKey: key)
        return all[index]
    }()

    private static let newFilm = OpeningFilm.takeNext()
    /// Sahne bitti ya da hiç gösterilmedi. Yeni içerik penceresi sahnenin üstüne açılmaz.
    private(set) static var isOver = false

    @Environment(AppModel.self) private var model
    @Environment(WeatherModel.self) private var weather
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Self.enabledKey) private var isEnabled = true
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple
    @AppStorage(AppColor.alwaysDarkKey) private var alwaysDark = false
    @Environment(\.colorScheme) private var scheme
    @State private var isFinished = false
    @State private var clock = SceneClock()
    /// Resimleri açılmış film, hazır olunca diskteki halinin yerine geçer.
    @State private var film: OpeningFilm?
    /// Ana sayfaya geçilirken sahne son karesinde durur, geçiş takılmaz.
    @State private var isLeaving = false

    func body(content: Content) -> some View {
        content.overlay {
            if isEnabled, !isFinished, !reduceMotion {
                TimelineView(.animation(paused: isLeaving)) { timeline in
                    FamilyScene(sky: sky, isDay: isDay, icon: icon, time: clock.time(at: timeline.date),
                        programme: Self.programme, newFilm: film ?? Self.newFilm, isStormy: weather.recentCode.map { (95...99).contains($0) } ?? false)
                }
                .environment(\.colorScheme, alwaysDark ? .dark : scheme)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture { finish() }
                .overlay(alignment: .bottomTrailing) {
                    Button { finish() } label: {
                        Label(tr("Atla"), systemImage: "forward.end.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.black.opacity(0.45), in: .capsule)
                            .overlay { Capsule().strokeBorder(.white.opacity(0.3)) }
                    }
                    .foregroundStyle(.white)
                    .padding(20)
                }
                .transition(.opacity)
                .task {
                    weather.refreshIfAllowed()
                    await play()
                    if !Task.isCancelled { finish() }
                }
                .task { film = await Self.newFilm?.prepared() }
            }
        }
        .onAppear { if !isEnabled || reduceMotion { Self.isOver = true } }
        .task(id: model.lastRefresh) {
            guard isEnabled, model.lastRefresh != nil else { return }
            // Açılışı yavaşlatmasın diye listeler geldikten sonra hazırlanır.
            repeat {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
            } while model.isLoading(.movie)
            await OpeningFilm.prepareNext(from: model)
        }
    }

    private var sky: Sky {
        Sky(
            lastCode: weather.recentCode ?? WeatherModel.lastCode, isRecent: weather.recentCode != nil,
            month: Calendar.current.component(.month, from: .now))
    }

    private var isDay: Bool {
        weather.weather?.isDay ?? (7..<18).contains(Calendar.current.component(.hour, from: .now))
    }

    /// Sahne bitene, sonra da alttaki sayfa kurulup telefon boşalana kadar bekler.
    private func play() async {
        let opening = ContinuousClock.now
        while clock.elapsed < Self.duration, opening.duration(to: .now) < .seconds(5) {
            guard (try? await Task.sleep(for: .seconds(0.03))) != nil else { return }
        }
        let end = ContinuousClock.now
        var calm = 0
        while calm < 3, end.duration(to: .now) < .seconds(0.7) {
            let before = ContinuousClock.now
            guard (try? await Task.sleep(for: .seconds(0.016))) != nil else { return }
            calm = before.duration(to: .now) < .seconds(0.03) ? calm + 1 : 0
        }
    }

    private func finish() {
        Self.isOver = true
        isLeaving = true
        withAnimation(.easeOut(duration: 0.35)) { isFinished = true }
    }
}

/// Sahnenin saati. Telefon bir an meşgul olursa sahne ileri atlamaz, kaldığı yerden sürer.
@MainActor
private final class SceneClock {
    private(set) var elapsed = 0.0
    private var last: Date?

    func time(at date: Date) -> Double {
        if let last { elapsed += min(max(0, date.timeIntervalSince(last)), 1 / 30) }
        last = date
        return elapsed
    }
}

/// Sahnenin `time` saniyesindeki hâli. Çizim 400 birim genişliğe göre yapılır, ekrana sığacak kadar büyütülür.
struct FamilyScene: View {
    let sky: Sky
    let isDay: Bool
    /// Televizyonda görünen simge.
    let icon: AppColor
    let time: Double
    var programme = Programme.match
    /// `newFilm` yayınında afişi gösterilen film.
    var newFilm: OpeningFilm?
    /// Gök gürültülü havada bir kez şimşek çakar.
    var isStormy = false

    enum Programme: CaseIterable { case newFilm, match, film, dolphin, space, cartoon, concert }

    private static let wall = Color(hex: 0x171A24)
    private static let skin = Color(hex: 0xE8B58F)
    /// Televizyondaki maçta topun ağlara gittiği, öteki yayınlarda en heyecanlı an. Çocuklar da o an kollarını kaldırır.
    private static let goalTime = 1.95
    /// Pencerelerin sol kenarı.
    private static let windows = [18.0, 318.0]

    var body: some View {
        Canvas { context, size in
            // Yazı dahil sahnenin yüksekliği 600 birim.
            let scale = min(size.width / 400, size.height / 600)
            // Televizyonun ortası (200, 154) ekranın ortasından sahnedeki yerine kayar.
            context.translateBy(x: size.width / 2, y: size.height / 2 - 146 * scale * pulledBack)
            context.scaleBy(x: scale * zoom, y: scale * zoom)
            context.translateBy(x: -200, y: -154)
            draw(in: context)
        }
        .background(Self.wall)
    }

    /// Kameranın geri çekilmesi: 0 iken yalnızca televizyonun ekranı, 1 iken bütün oda görünür.
    private var pulledBack: Double {
        let progress = min(1, max(0, (time - 0.5) / 1.4))
        return progress * progress * (3 - 2 * progress)
    }

    private var zoom: Double { pow(9, 1 - pulledBack) }

    private func draw(in context: GraphicsContext) {
        let light = 0.88 + 0.12 * sin(time * 9)
        drawWindow(x: Self.windows[0], hasSun: false, in: context)
        drawWindow(x: Self.windows[1], hasSun: true, in: context)

        let glow = Color(hex: 0x8A6AFF)
        context.fill(
            Path(CGRect(x: -1000, y: -1000, width: 2400, height: 1262)),
            with: .radialGradient(
                Gradient(colors: [glow.opacity(0.42 * light), glow.opacity(0)]),
                center: CGPoint(x: 200, y: 170), startRadius: 20, endRadius: 230))
        drawTelevision(in: context)

        context.fill(Path(CGRect(x: -1000, y: 262, width: 2400, height: 1400)), with: .color(Color(hex: 0x232733)))
        context.oval(
            200, 330, 190, 34,
            Color(red: (70 + 30 * light) / 255, green: (60 + 30 * light) / 255, blue: (84 + 40 * light) / 255))
        for x in Self.windows { drawSunOnFloor(x: x, in: context) }

        drawPlant(in: context)
        drawRoomDetails(in: context)
        drawCat(in: context)

        let cheer = ease((time - Self.goalTime) / 0.35)
        drawPerson(x: 92, y: 352, scale: 1.12, hair: 0x2B211D, shirt: 0x3F7D6B, phase: 0, in: context)
        drawPerson(x: 308, y: 354, scale: 1.05, hair: 0x6B3F26, shirt: 0xB5475F, style: .long, phase: 1.6, in: context)
        drawPerson(x: 166, y: 380, scale: 0.8, hair: 0x3A2A20, shirt: 0xE0A13A, phase: 3, arms: cheer, in: context)
        drawPerson(
            x: 236, y: 380, scale: 0.8, hair: 0x5A3521, shirt: 0x7B62C9, style: .pigtails, phase: 4.4, arms: cheer,
            in: context)
        for x in Self.windows { drawSunbeam(x: x, in: context) }
        drawSofa(in: context)
        if lightning > 0 {
            context.box(-1000, -1000, 2400, 3000, 0, Color(hex: 0xBFD0FF).opacity(0.14 * lightning))
        }

        var title = context
        title.opacity = min(1, max(0, (time - 1.8) / 0.4))
        drawName(in: title)
    }

    /// Uygulamanın adı. "Olc" sözcüğünün c harfi mor kutu içinde beyaz ay yıldızdır, kutu S harfinin boyunda ve hizasındadır.
    private func drawName(in context: GraphicsContext) {
        func text(_ string: String) -> GraphicsContext.ResolvedText {
            context.resolve(Text(string).font(.system(size: 38, weight: .bold)).foregroundStyle(.white))
        }
        let middle = CGPoint(x: 200, y: 565)
        guard let letter = appName.firstIndex(where: { $0 == "c" || $0 == "C" }) else {
            return context.draw(text(appName), at: middle)
        }
        let before = text(String(appName[..<letter]))
        let after = text(String(appName[appName.index(after: letter)...]))
        let unlimited = CGSize(width: 1000, height: 1000)
        let beforeWidth = before.measure(in: unlimited).width
        let side = 28.0
        let gap = 2.5
        // Büyük harflerin ortası, satırın ortasının hemen altındadır.
        let letterMiddle = middle.y + 0.5
        let boxWidth = side + 2 * gap
        var x = middle.x - (beforeWidth + boxWidth + after.measure(in: unlimited).width) / 2
        context.draw(before, at: CGPoint(x: x, y: middle.y), anchor: .leading)
        x += beforeWidth + gap
        let box = CGRect(x: x, y: letterMiddle - side / 2, width: side, height: side)
        context.fill(
            Path(roundedRect: box, cornerRadius: 6.5),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0xB45CFF), Color(hex: 0x7A2BE0)]),
                startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)))
        let radius = 10.4
        let hollow = circle(box.midX + 0.34 * radius, box.midY, 0.81 * radius)
        context.fill(circle(box.midX, box.midY, radius).subtracting(hollow), with: .color(.white))
        let starCenter = CGPoint(x: box.midX + 0.44 * radius, y: box.midY)
        context.fill(star(at: starCenter, radius: 0.5 * radius), with: .color(.white))
        context.draw(after, at: CGPoint(x: box.maxX + gap, y: middle.y), anchor: .leading)
    }

    private func circle(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// Bir ucu yukarı bakan beş köşeli yıldız.
    private func star(at center: CGPoint, radius: Double) -> Path {
        var path = Path()
        path.addLines(
            (0..<10).map { index in
                let angle = -Double.pi / 2 + Double(index) * .pi / 5
                let distance = index.isMultiple(of: 2) ? radius : radius * 0.382
                return CGPoint(x: center.x + distance * cos(angle), y: center.y + distance * sin(angle))
            })
        path.closeSubpath()
        return path
    }

    private func drawWindow(x: Double, hasSun: Bool, in context: GraphicsContext) {
        let frame = Color(hex: 0x3B3F4C)
        let isGrey = sky == .rain || sky == .cloudy
        context.box(x - 4, 56, 72, 124, 8, frame)

        var view = context
        view.clip(to: Path(roundedRect: CGRect(x: x, y: 60, width: 64, height: 116), cornerRadius: 5))
        view.box(x, 60, 64, 116, 0, Color(hex: isDay ? (isGrey ? 0x7F90A8 : 0x8CC8F2) : 0x1B2A4A))
        if !isDay, !isGrey { drawStars(x: x, in: view) }
        if isGrey {
            // Bulutlar yavaşça kayar.
            let x = x + 5 * sin(time * 0.5 + x)
            let cloud = Color(hex: isDay ? 0xC3CCD9 : 0x5B6680)
            view.oval(x + 8, 70, 16, 11, cloud)
            view.oval(x + 28, 66, 20, 14, cloud)
            view.oval(x + 52, 71, 17, 12, cloud)
        } else if hasSun {
            let radius: Double = isDay ? 13 : 10
            view.oval(x + 44, 82, radius, radius, Color(hex: isDay ? 0xFFD75E : 0xF3ECD0))
        }
        let (near, far) = ground
        view.oval(x + 20, 184, 46, 20, Color(hex: near))
        view.oval(x + 58, 186, 40, 16, Color(hex: far))
        if !isDay { drawTownLights(x: x, in: view) }
        if sky == .cloudy, isDay { drawBird(x: x, in: view) }
        if sky == .snow, !hasSun { drawSnowman(x: x + 46, in: view) }
        drawFalling(x: x, in: view)
        if sky == .rain { drawDrops(x: x, in: view) }
        if sky == .snow { drawFrost(x: x, in: view) }
        if lightning > 0 { view.box(x, 60, 64, 116, 0, Color(hex: 0xE6EEFF).opacity(0.75 * lightning)) }

        context.box(x + 30.5, 60, 3, 116, 0, frame)
        context.box(x, 116, 64, 3, 0, frame)
        context.box(x - 7, 178, 78, 7, 3, Color(hex: 0x4A4F5E))
        if sky == .snow {
            // Pervazda biriken kar.
            let snow = Color(hex: isDay ? 0xF4F8FF : 0xC9D6EC)
            context.box(x - 5, 174.5, 74, 5, 2.5, snow)
            context.oval(x + 14, 175.5, 13, 4, snow)
            context.oval(x + 48, 175.5, 16, 5, snow)
        }
    }

    /// Şimşeğin parlaklığı, 0 ile 1 arası. Göz yormasın diye tek sefer çakar ve yumuşak söner.
    private var lightning: Double {
        guard isStormy, time > 1.6 else { return 0 }
        return max(0, 1 - (time - 1.6) / 0.6)
    }

    private func drawStars(x: Double, in context: GraphicsContext) {
        for index in 0..<11 {
            let twinkle = 0.45 + 0.55 * abs(sin(time * 1.8 + Double(index) * 1.3))
            let size = 0.6 + 0.35 * Double(index % 3)
            context.oval(
                x + 4 + Double(index * 23 % 58), 65 + Double(index * 31 % 80), size, size, .white.opacity(twinkle))
        }
        // Sol pencereden bir yıldız kayar.
        let fall = (time - 2) / 0.5
        guard x < 100, fall > 0, fall < 1 else { return }
        var trail = Path()
        trail.move(to: CGPoint(x: x + 56 - 44 * fall, y: 68 + 30 * fall))
        trail.addLine(to: CGPoint(x: x + 70 - 44 * fall, y: 58.5 + 30 * fall))
        context.stroke(
            trail, with: .color(.white.opacity(0.9 * (1 - fall))), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    /// Gece tepelerin üstünde yanan ev ışıkları.
    private func drawTownLights(x: Double, in context: GraphicsContext) {
        for index in 0..<6 {
            context.box(
                x + 5 + Double(index) * 10, 170 + Double(index * 5 % 7) - 2, 1.8, 1.8, 0.4,
                Color(hex: 0xFFD27A).opacity(0.7 + 0.3 * sin(time * 2 + Double(index))))
        }
    }

    private func drawBird(x: Double, in context: GraphicsContext) {
        let left = x - 8 + (time * 26).truncatingRemainder(dividingBy: 84)
        let flap = 3 * sin(time * 12)
        var wings = Path()
        wings.move(to: CGPoint(x: left - 5, y: 102 - flap))
        wings.addQuadCurve(to: CGPoint(x: left, y: 103), control: CGPoint(x: left - 2, y: 99 - flap))
        wings.addQuadCurve(to: CGPoint(x: left + 5, y: 102 - flap), control: CGPoint(x: left + 2, y: 99 - flap))
        context.stroke(wings, with: .color(Color(hex: 0x3A4356)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
    }

    private func drawSnowman(x: Double, in context: GraphicsContext) {
        let body = Color(hex: isDay ? 0xFFFFFF : 0xD6E0F2)
        let coal = Color(hex: 0x20242E)
        context.oval(x, 163, 9.5, 9, body)
        context.oval(x, 149, 6.5, 6.5, body)
        context.box(x - 6, 154, 12, 2.6, 1.2, Color(hex: 0xE23B3B))
        context.oval(x - 2.2, 148, 0.8, 0.8, coal)
        context.oval(x + 2.2, 148, 0.8, 0.8, coal)
        context.box(x, 149.6, 5, 1.4, 0.7, Color(hex: 0xFF9A3C))
        context.box(x - 6, 142, 12, 1.6, 0.6, coal)
        context.box(x - 4, 136, 8, 6.5, 1, coal)
    }

    /// Camdan aşağı süzülen damlalar.
    private func drawDrops(x: Double, in context: GraphicsContext) {
        for index in 0..<8 {
            let speed = 9 + Double(index % 4) * 6
            let y = 60 + (Double(index * 53 % 116) + time * speed).truncatingRemainder(dividingBy: 116)
            let left = x + 4 + Double(index * 19 % 57)
            context.box(left - 0.5, y - 11, 1, 11, 0.5, .white.opacity(0.22))
            context.oval(left, y, 1.7, 2.3, Color(hex: 0xDDEEFF).opacity(0.85))
        }
    }

    /// Camın köşelerindeki buz.
    private func drawFrost(x: Double, in context: GraphicsContext) {
        var frost = context
        frost.addFilter(.blur(radius: 2.5))
        for (left, top) in [(x, 60.0), (x + 64, 60), (x, 176), (x + 64, 176)] {
            frost.oval(left, top, 17, 13, .white.opacity(0.55))
        }
    }

    /// Havaya göre odadaki küçük ayrıntılar: yağmurda şemsiye ve çizme, karda sıcak içecek.
    private func drawRoomDetails(in context: GraphicsContext) {
        switch sky {
        case .rain:
            var umbrella = Path()
            umbrella.move(to: CGPoint(x: 60, y: 206))
            umbrella.addLine(to: CGPoint(x: 51, y: 254))
            umbrella.addLine(to: CGPoint(x: 69, y: 254))
            umbrella.closeSubpath()
            context.box(59, 254, 2, 13, 1, Color(hex: 0x2B2E38))
            context.fill(umbrella, with: .color(Color(hex: 0xE2574C)))
            context.box(59, 200, 2, 10, 1, Color(hex: 0xC98A5A))
            context.oval(60, 268, 15, 3, Color(hex: 0x9CC7F0).opacity(0.35))
            for left in [22.0, 36] {
                context.box(left, 248, 9, 18, 2.5, Color(hex: 0xF2C14E))
                context.box(left, 260, 14, 7, 3, Color(hex: 0xF2C14E))
            }
        case .snow:
            for (index, left) in [112.0, 278].enumerated() {
                context.box(left, 221, 11, 11, 2.5, Color(hex: index == 0 ? 0xE2574C : 0x5BA4E2))
                for step in 0..<3 {
                    let rise = (time * 0.7 + Double(step) / 3).truncatingRemainder(dividingBy: 1)
                    context.oval(
                        left + 5.5 + 2.5 * sin(time * 3 + Double(step) * 2), 218 - 16 * rise, 2 + 2 * rise, 2 + 2 * rise,
                        .white.opacity(0.32 * (1 - rise)))
                }
            }
        case .leaves:
            // Pencereden giren bir yaprak halıya konar.
            let fall = min(1, max(0, (time - 1) / 1.6))
            var leaf = context
            leaf.translateBy(x: 330 - 66 * fall + 12 * sin(fall * 9), y: 150 + 178 * fall)
            leaf.rotate(by: .radians(5 * fall))
            leaf.oval(0, 0, 6, 3.2, Color(hex: 0xE08A2E))
        case .clear, .cloudy: break
        }
    }

    /// Pencereden giren ışığın gücü, 0 ile 1 arası. Hava açıkken gündüz güneş, gece daha hafif ay ışığı girer.
    private var sunlight: Double {
        sky == .clear ? ease((time - 0.9) / 1.3) * (isDay ? 1 : 0.5) : 0
    }

    /// Güneş ve ay sağ üstte durduğu için ışık sola doğru iner. Pencerenin dört camı yere eğik düşer.
    private func drawSunOnFloor(x: Double, in context: GraphicsContext) {
        guard sunlight > 0 else { return }
        var floor = context
        floor.blendMode = .plusLighter
        floor.addFilter(.blur(radius: 1.6))
        /// `across` ve `down` camın içindeki yerdir, 0 ile 1 arası.
        func point(_ across: Double, _ down: Double) -> CGPoint {
            CGPoint(x: x - 14 - 38 * down + (64 + 8 * down) * across, y: 272 + 64 * down)
        }
        for (left, right) in [(0.0, 0.46), (0.54, 1.0)] {
            for (top, bottom) in [(0.0, 0.46), (0.54, 1.0)] {
                var pane = Path()
                pane.addLines([point(left, top), point(right, top), point(right, bottom), point(left, bottom)])
                pane.closeSubpath()
                floor.fill(pane, with: .color(Color(hex: isDay ? 0xFFC766 : 0x9DB8FF).opacity(0.42 * sunlight)))
            }
        }
    }

    /// Pencereden yere inen ışık huzmesi ve içinde uçuşan tozlar.
    private func drawSunbeam(x: Double, in context: GraphicsContext) {
        guard sunlight > 0 else { return }
        let warm = Color(hex: isDay ? 0xFFD98A : 0xAFC6FF)
        var beam = context
        beam.blendMode = .plusLighter
        var shape = Path()
        shape.addLines([
            CGPoint(x: x, y: 60), CGPoint(x: x + 64, y: 60), CGPoint(x: x + 64, y: 176),
            CGPoint(x: x + 20, y: 336), CGPoint(x: x - 52, y: 336),
        ])
        shape.closeSubpath()
        var soft = beam
        soft.addFilter(.blur(radius: 5))
        soft.fill(
            shape,
            with: .linearGradient(
                Gradient(colors: [warm.opacity(0.3 * sunlight), warm.opacity(0.05 * sunlight)]),
                startPoint: CGPoint(x: x + 40, y: 60), endPoint: CGPoint(x: x - 16, y: 336)))
        for index in 0..<9 {
            let number = Double(index)
            let down = (Double(index * 41 % 97) / 97 + time * 0.03).truncatingRemainder(dividingBy: 1)
            let across = 0.15 + 0.7 * Double(index * 29 % 31) / 31
            let left = x - 52 * down + 64 * across + 3 * sin(time * 1.1 + number)
            let twinkle = 0.5 + 0.5 * sin(time * 2 + number * 1.7)
            beam.oval(left, 70 + 250 * down, 1.1, 1.1, warm.opacity(0.75 * twinkle * sunlight))
        }
    }

    private var ground: (UInt32, UInt32) {
        switch sky {
        case .snow: (0xDFE8F5, 0xCFDCEE)
        case .leaves: (0x8A6A3A, 0xA5793C)
        default: isDay ? (0x5F9B57, 0x4F8A4B) : (0x24473F, 0x1D3B36)
        }
    }

    private func drawFalling(x: Double, in context: GraphicsContext) {
        let count = switch sky {
        case .snow: 22
        case .rain: 26
        case .leaves: 9
        case .clear, .cloudy: 0
        }
        for index in 0..<count {
            let number = Double(index)
            let speed = switch sky {
            case .rain: 170 + Double(index % 5) * 20
            case .snow: 26 + Double(index % 5) * 7
            default: 22 + Double(index % 4) * 6
            }
            let first = Double(index * 73 % 97) / 97 * 122
            let y = 57 + (first + max(0, time) * speed).truncatingRemainder(dividingBy: 122)
            let left = x + Double(index * 37 % 64)
            switch sky {
            case .rain:
                context.box(left, y, 1.3, 9, 0.6, Color(hex: 0xBEDCFF).opacity(0.75))
            case .snow:
                let radius = 1.2 + Double(index % 3) * 0.5
                context.oval(left + 4 * sin(time * 1.6 + number), y, radius, radius, .white.opacity(0.9))
            default:
                let colors: [UInt32] = [0xE08A2E, 0xC9552B, 0xE6B13C]
                context.oval(
                    left + 7 * sin(time * 1.3 + number), y, 3.4, 2 * abs(cos(time * 2 + number)) + 0.6,
                    Color(hex: colors[index % 3]))
            }
        }
    }

    private func drawTelevision(in context: GraphicsContext) {
        context.box(96, 90, 208, 128, 10, Color(hex: 0x050608))
        let picture = CGRect(x: 103, y: 97, width: 194, height: 114)
        let screen = Path(roundedRect: picture, cornerRadius: 6)
        context.fill(screen, with: .color(icon.tint))
        context.fill(
            screen,
            with: .linearGradient(
                Gradient(colors: [.black.opacity(0.35), .black.opacity(0.8)]),
                startPoint: picture.origin, endPoint: CGPoint(x: picture.maxX, y: picture.maxY)))
        let broadcast = ease((time - 1.05) / 0.35)
        if broadcast > 0 {
            var show = context
            show.clip(to: screen)
            show.opacity = broadcast
            switch programme {
            case .newFilm: if let newFilm { drawNewFilm(newFilm, in: show) }
            case .match: drawMatch(in: show)
            case .film: drawFilm(in: show)
            case .dolphin: drawDolphin(in: show)
            case .space: drawSpace(in: show)
            case .cartoon: drawCartoon(in: show)
            case .concert: drawConcert(in: show)
            }
        }
        // Yakındayken simge ekranı kaplamasın diye odadan daha yavaş küçülür.
        let size = pow(zoom, -0.66)
        var symbol = context
        symbol.opacity = 1 - broadcast
        symbol.translateBy(x: 200, y: 154)
        symbol.scaleBy(x: size, y: size)
        let square = CGRect(x: -48, y: -48, width: 96, height: 96)
        let outline = Path(roundedRect: square, cornerRadius: 22, style: .continuous)
        var shadow = symbol
        shadow.addFilter(.shadow(color: .black.opacity(0.6), radius: 6 * size, y: 3 * size))
        shadow.fill(outline, with: .color(.black))
        var face = symbol
        face.clip(to: outline)
        face.draw(Image(icon.picture), in: square)
        symbol.stroke(outline, with: .color(.white.opacity(0.25)), lineWidth: 0.8)

        context.box(80, 232, 240, 16, 5, Color(hex: 0x4B3A30))
        context.box(100, 248, 10, 14, 2, Color(hex: 0x3A2D25))
        context.box(290, 248, 10, 14, 2, Color(hex: 0x3A2D25))
        context.box(170, 218, 60, 14, 3, Color(hex: 0x0B0C10))
    }

    /// Televizyondaki kısa futbol sahnesi: oyuncu vurur, kaleci yetişemez, gol olur.
    private func drawMatch(in context: GraphicsContext) {
        let kick = Self.goalTime - 0.45
        let isGoal = time >= Self.goalTime
        context.box(103, 97, 194, 36, 0, Color(hex: 0x26304D))
        let shirts: [UInt32] = [0xE25B5B, 0xF2C14E, 0xE9EDF5, 0x5BA4E2]
        for index in 0..<60 {
            let row = Double(index / 20)
            let jump = isGoal ? 2.4 * abs(sin(time * 11 + Double(index))) : 0.5 * sin(time * 3 + Double(index))
            context.oval(
                108 + Double(index % 20) * 9.7 + row * 3, 108 + row * 9 - jump, 3, 3.4,
                Color(hex: shirts[index * 7 % 4]).opacity(0.85))
        }
        context.box(103, 131, 194, 7, 0, Color(hex: 0xF0F2F7))
        for index in 0..<7 {
            context.box(103 + Double(index) * 28, 138, 28, 74, 0, Color(hex: index.isMultiple(of: 2) ? 0x3E9B4F : 0x48AA5A))
        }

        let white = Color.white
        var net = Path()
        for step in 0...6 {
            let x = 250 + Double(step) * 6
            net.move(to: CGPoint(x: x, y: 122))
            net.addLine(to: CGPoint(x: x, y: 170))
            net.move(to: CGPoint(x: 250, y: 122 + Double(step) * 8))
            net.addLine(to: CGPoint(x: 286, y: 122 + Double(step) * 8))
        }
        context.stroke(net, with: .color(white.opacity(0.45)), lineWidth: 0.6)
        var posts = Path()
        posts.addLines([CGPoint(x: 250, y: 170), CGPoint(x: 250, y: 122), CGPoint(x: 286, y: 122), CGPoint(x: 286, y: 170)])
        context.stroke(posts, with: .color(white), lineWidth: 2.2)

        let run = min(1, max(0, (time - 1.05) / (kick - 1.05)))
        drawPlayer(x: 122 + 24 * run, y: 190, shirt: 0xE23B3B, lean: 0, stride: time < kick ? sin(time * 22) : 0.9, in: context)
        let dive = ease((time - kick - 0.12) / 0.4)
        drawPlayer(x: 262 - 8 * dive, y: 170 - 4 * dive, shirt: 0xF2C14E, lean: -1.1 * dive, stride: 0.3, in: context)

        let flight = min(1, max(0, (time - kick) / 0.45))
        let drop = ease((time - Self.goalTime) / 0.4)
        let ball = CGPoint(
            x: 158 + 120 * flight, y: 189 - 56 * flight - 14 * sin(flight * .pi) + 32 * drop)
        context.oval(ball.x, ball.y, 4, 4, white)
        context.oval(ball.x, ball.y, 1.5, 1.5, Color(hex: 0x20242E))

        guard isGoal else { return }
        let pop = 0.5 + 0.5 * ease((time - Self.goalTime) / 0.25) + 0.05 * sin(time * 9)
        var shout = context
        shout.translateBy(x: 186, y: 158)
        shout.rotate(by: .degrees(-5))
        shout.scaleBy(x: pop, y: pop)
        shout.addFilter(.shadow(color: .black.opacity(0.55), radius: 3, y: 2))
        shout.draw(
            Text("GOL!").font(.system(size: 40, weight: .black, design: .rounded)).foregroundStyle(Color(hex: 0xFFE15A)),
            at: .zero)
    }

    /// Televizyondaki kısa film sahnesi: gün batımında giden araba yıkık köprünün üstünden atlar.
    private func drawFilm(in context: GraphicsContext) {
        context.fill(
            Path(CGRect(x: 103, y: 97, width: 194, height: 114)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: 0x3B2C6E), Color(hex: 0xE0607A), Color(hex: 0xFFB45E)]),
                startPoint: CGPoint(x: 200, y: 97), endPoint: CGPoint(x: 200, y: 180)))
        context.oval(232, 160, 21, 21, Color(hex: 0xFFE3A0))
        // Uzaktaki binalar yavaş, yakındaki yol hızlı kayar.
        for index in 0..<14 {
            let height = 18 + Double(index * 37 % 30)
            let x = 100 + (Double(index) * 20 - time * 14 + 280).truncatingRemainder(dividingBy: 280) - 40
            context.box(x, 180 - height, 16, height, 0, Color(hex: 0x4A2F63))
            context.box(x + 4, 186 - height, 3, 3, 0, Color(hex: 0xFFD98A).opacity(0.8))
        }
        let gapStart = 200 - (time - Self.goalTime) * 150
        let road = Color(hex: 0x241A33)
        context.box(-200, 180, gapStart + 200, 40, 0, road)
        context.box(gapStart + 62, 180, 500, 40, 0, road)
        for index in 0..<30 {
            let x = gapStart - 14 - Double(index) * 24
            context.box(x - 10, 187, 10, 1.8, 0, Color(hex: 0xFFD98A).opacity(0.8))
            context.box(gapStart + 72 + Double(index) * 24, 187, 10, 1.8, 0, Color(hex: 0xFFD98A).opacity(0.8))
        }

        // Yol 62 birimlik boşluğu yaklaşık 0,4 saniyede geçer, araba biraz önce kalkıp biraz sonra iner.
        let jump = min(1, max(0, (time - Self.goalTime + 0.2) / 0.85))
        var car = context
        car.translateBy(x: 180, y: 180 - 26 * sin(jump * .pi) + (jump == 0 ? 0.5 * sin(time * 40) : 0))
        car.rotate(by: .radians(-0.24 * sin(jump * 2 * .pi)))
        car.box(-24, -14, 48, 10, 4, Color(hex: 0xE23B3B))
        car.box(-13, -22, 26, 11, 5, Color(hex: 0xC92F2F))
        car.box(-10, -20, 9, 7, 2, Color(hex: 0xBFE3FF))
        car.box(1, -20, 9, 7, 2, Color(hex: 0xBFE3FF))
        car.box(21, -12, 4, 3, 1, Color(hex: 0xFFF1B8))
        for x in [-14.0, 14] {
            car.oval(x, -4, 5, 5, Color(hex: 0x14121A))
            car.oval(x, -4, 2, 2, Color(hex: 0xC9CDD6))
        }
        // Sinema şeritleri.
        context.box(103, 97, 194, 12, 0, .black)
        context.box(103, 199, 194, 12, 0, .black)
    }

    /// IPTV'ye yeni eklenen film: arkada sahneleri akar, yoksa afişin karartılmış hâli büyür. Önde afişi ve adı.
    private func drawNewFilm(_ film: OpeningFilm, in context: GraphicsContext) {
        fillPicture([0x14121A, 0x0A0910], in: context)
        if film.scenes.isEmpty {
            var back = context
            back.opacity *= 0.4
            let width = 206 + 14 * max(0, time - 1)
            let height = width / film.ratio
            back.draw(film.poster, in: CGRect(x: 200 - width / 2, y: 154 - height * 0.4, width: width, height: height))
        } else {
            drawScenes(film.scenes, in: context)
        }

        let slide = ease((time - 1.3) / 0.5)
        // Sahneler görünsün diye afiş küçülüp alta iner.
        let posterHeight = film.scenes.isEmpty ? 98.0 : 64
        let posterWidth = min(82, posterHeight * film.ratio)
        let top = 204 - posterHeight
        let frame = CGRect(x: 111 - 24 * (1 - slide), y: top, width: posterWidth, height: posterHeight)
        var front = context
        front.opacity *= slide
        var shadow = front
        shadow.addFilter(.shadow(color: .black.opacity(0.7), radius: 5, y: 2))
        shadow.fill(Path(roundedRect: frame, cornerRadius: 4), with: .color(.black))
        var card = front
        card.clip(to: Path(roundedRect: frame, cornerRadius: 4))
        card.draw(film.poster, in: frame)

        let left = 111 + posterWidth + 9
        let label = film.scenes.isEmpty ? 118.0 : 158
        front.box(left, label, 52, 13, 6.5, Color(hex: 0xE23B3B))
        front.draw(
            Text(tr("YENİ FİLM")).font(.system(size: 8, weight: .heavy)).foregroundStyle(.white),
            at: CGPoint(x: left + 26, y: label + 6.5))
        front.draw(
            Text(film.name).font(.system(size: 12, weight: .bold)).foregroundStyle(.white),
            in: CGRect(x: left, y: label + 17, width: 291 - left, height: 206 - label - 17))
    }

    /// Film sahneleri yavaşça büyüyerek birbirine karışır.
    private func drawScenes(_ scenes: [OpeningFilm.Scene], in context: GraphicsContext) {
        let length = 2.4 / Double(scenes.count)
        for (index, scene) in scenes.enumerated() {
            let age = time - 1 - Double(index) * length
            guard age > 0 || index == 0, age < length + 0.3 else { continue }
            var picture = context
            if index > 0 { picture.opacity *= min(1, age / 0.25) }
            // Resim ekranı doldurur, taşan yanları kesilir.
            let height = max(114, 194 / scene.ratio) * (1.02 + 0.05 * max(0, age))
            let width = height * scene.ratio
            let drift = (index.isMultiple(of: 2) ? 1.0 : -1) * 3 * max(0, age)
            picture.draw(
                scene.picture, in: CGRect(x: 200 - width / 2 + drift, y: 154 - height / 2, width: width, height: height))
        }
        context.fill(
            Path(CGRect(x: 103, y: 97, width: 194, height: 114)),
            with: .linearGradient(
                Gradient(colors: [.clear, .black.opacity(0.8)]), startPoint: CGPoint(x: 200, y: 130),
                endPoint: CGPoint(x: 200, y: 211)))
    }

    private func fillPicture(_ colors: [UInt32], in context: GraphicsContext) {
        context.fill(
            Path(CGRect(x: 103, y: 97, width: 194, height: 114)),
            with: .linearGradient(
                Gradient(colors: colors.map { Color(hex: $0) }), startPoint: CGPoint(x: 200, y: 97),
                endPoint: CGPoint(x: 200, y: 211)))
    }

    /// Belgesel: denizden bir yunus sıçrar.
    private func drawDolphin(in context: GraphicsContext) {
        fillPicture([0x6CC3F2, 0xCDEFFC], in: context)
        context.oval(262, 118, 10, 10, Color(hex: 0xFFE27A))
        drawWave(y: 172, height: 3, speed: 2, color: 0x3E9FCF, in: context)

        let leap = min(1, max(0, (time - Self.goalTime + 0.4) / 1.1))
        if leap > 0, leap < 1 {
            var dolphin = context
            dolphin.translateBy(x: 145 + 110 * leap, y: 192 - 66 * sin(leap * .pi))
            dolphin.rotate(by: .radians(-0.95 * cos(leap * .pi)))
            let skin = Color(hex: 0x4C6A8C)
            dolphin.oval(0, 0, 21, 7.5, skin)
            dolphin.oval(2, 3, 14, 4, Color(hex: 0xD5E3EF))
            dolphin.oval(22, 1.5, 7, 2.4, skin)
            var fins = Path()
            fins.addLines([CGPoint(x: -3, y: -6), CGPoint(x: -9, y: -15), CGPoint(x: 6, y: -6)])
            fins.closeSubpath()
            fins.addLines([CGPoint(x: -17, y: 0), CGPoint(x: -31, y: -8), CGPoint(x: -26, y: 0), CGPoint(x: -31, y: 8)])
            fins.closeSubpath()
            dolphin.fill(fins, with: .color(skin))
            dolphin.oval(14, -2, 1.1, 1.1, Color(hex: 0x14121A))
        }
        drawWave(y: 184, height: 4, speed: 3, color: 0x2A83B8, in: context)
        drawWave(y: 197, height: 3, speed: 4, color: 0x1C6A9C, in: context)
    }

    private func drawWave(y: Double, height: Double, speed: Double, color: UInt32, in context: GraphicsContext) {
        var wave = Path()
        wave.move(to: CGPoint(x: 100, y: 214))
        for step in 0...40 {
            let x = 100 + Double(step) * 5
            wave.addLine(to: CGPoint(x: x, y: y + height * sin(x * 0.09 + time * speed)))
        }
        wave.addLine(to: CGPoint(x: 300, y: 214))
        wave.closeSubpath()
        context.fill(wave, with: .color(Color(hex: color)))
    }

    /// Bilim kurgu: roket halkalı gezegenin önünden geçer.
    private func drawSpace(in context: GraphicsContext) {
        fillPicture([0x0B0D26, 0x2A1B55], in: context)
        for index in 0..<34 {
            let drift = (Double(index * 67 % 200) - time * Double(6 + index % 3 * 6) + 400).truncatingRemainder(dividingBy: 200)
            let size = 0.6 + 0.4 * Double(index % 3)
            context.oval(100 + drift, 100 + Double(index * 43 % 108), size, size, .white.opacity(0.85))
        }
        context.oval(248, 134, 22, 22, Color(hex: 0xE58A5A))
        context.oval(242, 128, 13, 10, Color(hex: 0xF3AE7C))
        var ring = context
        ring.translateBy(x: 248, y: 134)
        ring.rotate(by: .radians(-0.35))
        ring.stroke(
            Path(ellipseIn: CGRect(x: -36, y: -7, width: 72, height: 14)), with: .color(Color(hex: 0xFFE1B0)), lineWidth: 2.4)

        let boost = max(0, time - Self.goalTime)
        var rocket = context
        rocket.translateBy(x: 140 + 22 * (time - 1) + 150 * boost * boost, y: 178 - 9 * (time - 1) - 60 * boost * boost)
        rocket.rotate(by: .radians(-0.38))
        let flame = (boost > 0 ? 26 : 13) + 4 * sin(time * 45)
        rocket.oval(-20 - flame / 2, 0, flame / 2 + 3, 5, Color(hex: 0xFF8A3C))
        rocket.oval(-19 - flame / 4, 0, flame / 4 + 2, 3, Color(hex: 0xFFE27A))
        for side in [-1.0, 1.0] {
            var fin = Path()
            fin.addLines([CGPoint(x: -8, y: 6 * side), CGPoint(x: -22, y: 14 * side), CGPoint(x: -18, y: 4 * side)])
            fin.closeSubpath()
            rocket.fill(fin, with: .color(Color(hex: 0xE23B3B)))
        }
        rocket.oval(0, 0, 22, 8, Color(hex: 0xF0F2F7))
        rocket.oval(17, 0, 6, 4.4, Color(hex: 0xE23B3B))
        rocket.oval(5, 0, 3.6, 3.6, Color(hex: 0x5BA4E2))
    }

    /// Çizgi film: fareyi kovalayan kedi muz kabuğuna basıp takla atar.
    private func drawCartoon(in context: GraphicsContext) {
        fillPicture([0xFFE9A8, 0xFFD27A], in: context)
        for index in 0..<5 {
            let x = 100 + (Double(index) * 56 - time * 60 + 560).truncatingRemainder(dividingBy: 280) - 40
            context.box(x, 116, 26, 30, 3, Color(hex: 0xE59A6B))
            context.box(x + 3, 119, 20, 24, 2, Color(hex: index.isMultiple(of: 2) ? 0x8CC8F2 : 0x9ED39A))
        }
        context.box(100, 188, 200, 26, 0, Color(hex: 0xA8653F))

        let hop = 3 * abs(sin(time * 14))
        let mouse = 234 + 60 * max(0, time - Self.goalTime)
        context.oval(mouse, 181 - hop, 9, 6.5, Color(hex: 0x8D93A6))
        context.oval(mouse + 9, 177 - hop, 5, 4.6, Color(hex: 0x8D93A6))
        context.oval(mouse + 6, 171 - hop, 3.6, 3.6, Color(hex: 0xF2B6C0))
        context.oval(mouse + 11, 176 - hop, 0.9, 0.9, Color(hex: 0x14121A))
        context.box(mouse + 14, 175 - hop, 8, 6, 1, Color(hex: 0xFFC93C))

        let tumble = min(1, max(0, (time - Self.goalTime) / 0.6))
        context.oval(182 - 60 * max(0, time - 1.7), 187, 7, 2, Color(hex: 0xFFE04A))
        var cat = context
        cat.translateBy(x: 160 + 22 * tumble, y: 172 - (tumble > 0 ? 34 * sin(tumble * .pi) : 1.4 * hop))
        cat.rotate(by: .radians(-2 * .pi * tumble))
        let fur = Color(hex: 0x4E566E)
        for (index, x) in [-13.0, -6, 6, 13].enumerated() {
            cat.oval(x + 5 * sin(time * 20 + Double(index) * 1.6), 13, 3, 5, fur)
        }
        cat.oval(0, 4, 20, 10, fur)
        cat.oval(20, -7, 10, 9, fur)
        for x in [14.0, 24] {
            var ear = Path()
            ear.addLines([CGPoint(x: x - 3.5, y: -12), CGPoint(x: x, y: -23), CGPoint(x: x + 4.5, y: -12)])
            ear.closeSubpath()
            cat.fill(ear, with: .color(fur))
        }
        for x in [18.0, 25] {
            cat.oval(x, -9, 3, 3.6, .white)
            cat.oval(x + 1, -9, 1.3, 1.8, Color(hex: 0x14121A))
        }
    }

    /// Konser: sahne ışıkları gezinir, nakaratta konfeti yağar.
    private func drawConcert(in context: GraphicsContext) {
        fillPicture([0x1A0F33, 0x4A1F6B], in: context)
        let lights: [UInt32] = [0xFF5CA8, 0x5BD0FF, 0xFFE15A, 0x9C7BFF]
        for (index, light) in lights.enumerated() {
            let x = 124 + Double(index) * 50
            let sway = 34 * sin(time * 2.2 + Double(index) * 1.5)
            var beam = Path()
            beam.addLines([CGPoint(x: x, y: 97), CGPoint(x: x + sway + 18, y: 190), CGPoint(x: x + sway - 18, y: 190)])
            beam.closeSubpath()
            context.fill(beam, with: .color(Color(hex: light).opacity(0.3)))
        }
        context.box(130, 178, 140, 10, 2, Color(hex: 0x0E0A1C))
        drawPlayer(x: 200, y: 178, shirt: 0xFFE15A, lean: 0.12 * sin(time * 8), stride: 0.7, in: context)
        drawPlayer(x: 158, y: 178, shirt: 0x5BD0FF, lean: 0.08 * sin(time * 8 + 1), stride: 0.6, in: context)
        drawPlayer(x: 242, y: 178, shirt: 0xFF5CA8, lean: 0.08 * sin(time * 8 + 2), stride: 0.6, in: context)
        if time > Self.goalTime {
            for index in 0..<36 {
                let fall = (time - Self.goalTime) * Double(60 + index % 4 * 18)
                let x = 106 + Double(index * 47 % 188) + 4 * sin(time * 5 + Double(index))
                context.box(x, 92 + fall - Double(index % 5) * 7, 3, 4, 0.6, Color(hex: lights[index % 4]))
            }
        }
        for index in 0..<17 {
            let x = 106 + Double(index) * 11.8
            let bounce = 3 * abs(sin(time * 8 + Double(index) * 0.7))
            context.oval(x, 206 - bounce, 6, 7, Color(hex: 0x0A0714))
            context.box(x + 4, 190 - bounce, 2.6, 16, 1.3, Color(hex: 0x0A0714))
        }
    }

    /// Televizyondaki küçük oyuncu. `y` ayağının yeridir.
    private func drawPlayer(
        x: Double, y: Double, shirt: UInt32, lean: Double, stride: Double, in context: GraphicsContext
    ) {
        var player = context
        player.translateBy(x: x, y: y)
        player.rotate(by: .radians(lean))
        for side in [-1.0, 1.0] {
            var leg = Path()
            leg.move(to: CGPoint(x: 0, y: -13))
            leg.addLine(to: CGPoint(x: 6 * stride * side, y: 0))
            player.stroke(leg, with: .color(Self.skin), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            var arm = Path()
            arm.move(to: CGPoint(x: 0, y: -24))
            arm.addLine(to: CGPoint(x: 7 * side, y: lean == 0 ? -18 : -32))
            player.stroke(arm, with: .color(Color(hex: shirt)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
        player.box(-4.5, -27, 9, 13, 3, Color(hex: shirt))
        player.box(-4.5, -16, 9, 5, 1.5, .white)
        player.oval(0, -31, 4, 4.4, Self.skin)
        player.oval(0, -33, 4, 2.6, Color(hex: 0x2B211D))
    }

    private func drawPlant(in context: GraphicsContext) {
        for (angle, length) in [(-0.7, 34.0), (-0.35, 46), (0, 52), (0.35, 46), (0.7, 34)] {
            var leaf = context
            leaf.translateBy(x: 352, y: 250)
            leaf.rotate(by: .radians(angle))
            leaf.oval(0, -length / 2, 5.5, length / 2, Color(hex: angle == 0 ? 0x4FA06C : 0x3C8459))
        }
        context.box(338, 246, 28, 30, 6, Color(hex: 0xC98A5A))
    }

    private func drawCat(in context: GraphicsContext) {
        let fur = Color(hex: 0xF0A45C)
        var cat = context
        cat.translateBy(x: 200, y: 312)
        var tail = Path()
        tail.move(to: CGPoint(x: 12, y: 14))
        tail.addQuadCurve(
            to: CGPoint(x: 32 + 5 * sin(time * 4), y: -6), control: CGPoint(x: 34, y: 16))
        cat.stroke(tail, with: .color(Color(hex: 0xE9964A)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        cat.oval(0, 4, 16, 18, fur)
        cat.oval(0, -17, 11.5, 10.5, fur)
        if sky == .snow { cat.box(-9, -9, 18, 5, 2.5, Color(hex: 0xE2574C)) }
        for side in [-1.0, 1.0] {
            var ear = Path()
            ear.move(to: CGPoint(x: 3 * side, y: -25))
            ear.addLine(to: CGPoint(x: 10 * side, y: -34))
            ear.addLine(to: CGPoint(x: 11.5 * side, y: -19))
            ear.closeSubpath()
            cat.fill(ear, with: .color(Color(hex: 0xE08A3C)))
        }
        for y in [-6.0, 1, 8] { cat.box(-7, y, 14, 2.6, 1.3, Color(hex: 0xD47C30)) }
    }

    private enum HairStyle { case short, long, pigtails }

    /// Arkadan görünen kişi. `arms` 0 iken kollar inik, 1 iken havadadır.
    private func drawPerson(
        x: Double, y: Double, scale: Double, hair: UInt32, shirt: UInt32, style: HairStyle = .short, phase: Double,
        arms: Double = 0, in context: GraphicsContext
    ) {
        let hair = Color(hex: hair)
        let shirt = Color(hex: shirt)
        let sway = sin(time * 3 + phase) * 1.6
        var person = context
        person.translateBy(x: x, y: y + sway)
        person.scaleBy(x: scale, y: scale)
        if arms > 0 {
            for side in [-1.0, 1.0] {
                var arm = Path()
                arm.move(to: CGPoint(x: 24 * side, y: 34))
                arm.addLine(to: CGPoint(x: 36 * side, y: 34 - 48 * arms))
                person.stroke(arm, with: .color(shirt), style: StrokeStyle(lineWidth: 13, lineCap: .round))
                person.oval(37 * side, 30 - 52 * arms, 7, 7, Self.skin)
            }
        }
        person.box(-34, 24, 68, 90, 26, shirt)
        person.box(-8, 12, 16, 20, 6, Color(hex: 0xD9A27C))
        person.oval(-22, 0, 5, 7, Self.skin)
        person.oval(22, 0, 5, 7, Self.skin)
        person.oval(0, -2, 22, 25, hair)
        switch style {
        case .short: break
        case .long: person.box(-23, -6, 46, 46, 18, hair)
        case .pigtails:
            for side in [-1.0, 1.0] {
                person.oval(24 * side, 8, 8, 13, hair)
                person.oval(20 * side, -2, 4, 4, Color(hex: 0xFF6B8A))
            }
        }
    }

    private func drawSofa(in context: GraphicsContext) {
        context.box(24, 404, 352, 110, 26, Color(hex: 0x8A4B3C))
        context.box(34, 414, 163, 70, 16, Color(hex: 0x9D5848))
        context.box(203, 414, 163, 70, 16, Color(hex: 0x9D5848))
        context.box(4, 424, 46, 96, 20, Color(hex: 0x7A4134))
        context.box(350, 424, 46, 96, 20, Color(hex: 0x7A4134))
    }

    /// 0 ile 1 arasında, sona doğru yavaşlayan ilerleme.
    private func ease(_ progress: Double) -> Double {
        1 - pow(1 - min(1, max(0, progress)), 3)
    }
}

extension GraphicsContext {
    fileprivate func box(
        _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double, _ color: Color
    ) {
        fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius), with: .color(color))
    }

    /// Ortası `x`, `y` olan oval.
    fileprivate func oval(_ x: Double, _ y: Double, _ radiusX: Double, _ radiusY: Double, _ color: Color) {
        fill(
            Path(ellipseIn: CGRect(x: x - radiusX, y: y - radiusY, width: radiusX * 2, height: radiusY * 2)),
            with: .color(color))
    }
}

extension Color {
    fileprivate init(hex: UInt32) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
