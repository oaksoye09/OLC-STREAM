import StreamCore
import SwiftUI

/// Uygulama açılırken görünen kısa sahne: televizyondaki simgeden geriye çekilince başındaki aile görünür. Dokununca hemen kapanır.
struct OpeningScene: ViewModifier {
    static let enabledKey = "acilisAnimasyonu"
    private static let duration = 3.4

    @Environment(WeatherModel.self) private var weather
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Self.enabledKey) private var isEnabled = true
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple
    @AppStorage(AppColor.alwaysDarkKey) private var alwaysDark = false
    @Environment(\.colorScheme) private var scheme
    @State private var isFinished = false
    @State private var start = Date.now
    /// Televizyonda her açılışta maç veya film oynar.
    @State private var programme = FamilyScene.Programme.allCases.randomElement() ?? .match

    func body(content: Content) -> some View {
        content.overlay {
            if isEnabled, !isFinished, !reduceMotion {
                TimelineView(.animation) { timeline in
                    FamilyScene(sky: sky, isDay: isDay, icon: icon, time: timeline.date.timeIntervalSince(start),
                        programme: programme)
                }
                .environment(\.colorScheme, alwaysDark ? .dark : scheme)
                .ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture { finish() }
                .overlay(alignment: .bottomTrailing) {
                    Button { finish() } label: {
                        Label("Atla", systemImage: "forward.end.fill")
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
                    start = .now
                    weather.refreshIfAllowed()
                    try? await Task.sleep(for: .seconds(Self.duration))
                    finish()
                }
            }
        }
    }

    private var sky: Sky {
        weather.recentCode.map(Sky.init(weatherCode:)) ?? Sky(month: Calendar.current.component(.month, from: .now))
    }

    private var isDay: Bool {
        weather.weather?.isDay ?? (7..<18).contains(Calendar.current.component(.hour, from: .now))
    }

    private func finish() {
        withAnimation(.easeOut(duration: 0.35)) { isFinished = true }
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

    enum Programme: CaseIterable { case match, film }

    private static let wall = Color(hex: 0x171A24)
    private static let skin = Color(hex: 0xE8B58F)
    /// Televizyondaki maçta topun ağlara gittiği, filmde arabanın uçtuğu an. Çocuklar da o an kollarını kaldırır.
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

        var title = context
        title.opacity = min(1, max(0, (time - 1.8) / 0.4))
        drawName(in: title)
    }

    /// Uygulamanın adı. "Olc" sözcüğünün c harfi mor kutu içinde beyaz ay yıldızdır, kutu küçük harflerin boyundadır.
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
        let side = 27.0
        let gap = 2.5
        // Yazının ortası satırın ortasıdır, küçük harflerin ortası ondan biraz aşağıdadır.
        let letterMiddle = middle.y + 3.5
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
        let radius = 10.0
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
        if isGrey {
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
        drawFalling(x: x, in: view)

        context.box(x + 30.5, 60, 3, 116, 0, frame)
        context.box(x, 116, 64, 3, 0, frame)
        context.box(x - 7, 178, 78, 7, 3, Color(hex: 0x4A4F5E))
    }

    /// Pencereden giren güneşin gücü, 0 ile 1 arası. Yalnızca gündüz ve hava açıkken, oda görünürken yavaşça artar.
    private var sunlight: Double {
        sky == .clear && isDay ? ease((time - 0.9) / 1.3) : 0
    }

    /// Güneş sağ üstte durduğu için ışık sola doğru iner. Pencerenin dört camı yere eğik düşer.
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
                floor.fill(pane, with: .color(Color(hex: 0xFFC766).opacity(0.42 * sunlight)))
            }
        }
    }

    /// Pencereden yere inen ışık huzmesi ve içinde uçuşan tozlar.
    private func drawSunbeam(x: Double, in context: GraphicsContext) {
        guard sunlight > 0 else { return }
        let warm = Color(hex: 0xFFD98A)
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
            case .match: drawMatch(in: show)
            case .film: drawFilm(in: show)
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
