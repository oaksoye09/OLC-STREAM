import StreamCore
import SwiftUI

/// Uygulama açılırken görünen kısa sahne: televizyondaki simgeden geriye çekilince başındaki aile görünür. Dokununca hemen kapanır.
struct OpeningScene: ViewModifier {
    static let enabledKey = "acilisAnimasyonu"
    private static let duration = 3.0

    @Environment(WeatherModel.self) private var weather
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Self.enabledKey) private var isEnabled = true
    @AppStorage(AppColor.iconKey) private var icon = AppColor.purple
    @AppStorage(AppColor.alwaysDarkKey) private var alwaysDark = false
    @Environment(\.colorScheme) private var scheme
    @State private var isFinished = false
    @State private var start = Date.now

    func body(content: Content) -> some View {
        content.overlay {
            if isEnabled, !isFinished, !reduceMotion {
                TimelineView(.animation) { timeline in
                    FamilyScene(sky: sky, isDay: isDay, icon: icon, time: timeline.date.timeIntervalSince(start))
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

    private static let wall = Color(hex: 0x171A24)
    private static let skin = Color(hex: 0xE8B58F)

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
        drawWindow(x: 18, hasSun: false, in: context)
        drawWindow(x: 318, hasSun: true, in: context)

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

        drawPlant(in: context)
        drawCat(in: context)

        let cheer = ease((time - 1.7) / 0.35)
        drawPerson(x: 92, y: 352, scale: 1.12, hair: 0x2B211D, shirt: 0x3F7D6B, phase: 0, in: context)
        drawPerson(x: 308, y: 354, scale: 1.05, hair: 0x6B3F26, shirt: 0xB5475F, style: .long, phase: 1.6, in: context)
        drawPerson(x: 166, y: 380, scale: 0.8, hair: 0x3A2A20, shirt: 0xE0A13A, phase: 3, arms: cheer, in: context)
        drawPerson(
            x: 236, y: 380, scale: 0.8, hair: 0x5A3521, shirt: 0x7B62C9, style: .pigtails, phase: 4.4, arms: cheer,
            in: context)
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
        // Yakındayken simge ekranı kaplamasın diye odadan daha yavaş küçülür.
        let size = pow(zoom, -0.66)
        var symbol = context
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
