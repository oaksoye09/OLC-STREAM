import StreamCore
import SwiftUI
import UIKit

extension Color {
    /// 0xRRGGBB
    init(code: UInt32) {
        self.init(red: Double((code >> 16) & 0xFF) / 255, green: Double((code >> 8) & 0xFF) / 255, blue: Double(code & 0xFF) / 255)
    }
}

/// Hava sayfasının arkası: üstte kayan bulutlar, aşağı doğru aynı havanın rengi. Sayfa kayarken yerinde durur.
struct SkyBackground: View {
    /// Hava henüz bilinmiyorsa boştur.
    let picture: String?
    @State private var image: UIImage?
    @Environment(\.isTabVisible) private var isTabVisible
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let fade: [Gradient.Stop] = [
        .init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.3), .init(color: .clear, location: 0.58),
    ]

    var body: some View {
        let tones = SkyTones(picture: picture ?? "")
        let clouds = CloudLook(picture: picture ?? "")
        GeometryReader { space in
            LinearGradient(stops: stops(tones), startPoint: .top, endPoint: .bottom)
            if hasSun { SunGlow(size: space.size.width) }
            if let image { still(image, in: space.size, opacity: clouds?.pictureOpacity ?? (isDay ? 0.5 : 0.8)) }
            if let clouds {
                MovingClouds(look: clouds, isMoving: isTabVisible && !reduceMotion)
                    .frame(width: space.size.width, height: space.size.height)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: picture)
        .task(id: picture) {
            let name = CloudLook(picture: picture ?? "")?.still ?? picture
            let isShown = !hasSun && CloudLook(picture: picture ?? "")?.pictureOpacity != 0
            let next = isShown ? name.flatMap(SkyPicture.image) : nil
            withAnimation(.easeInOut(duration: 0.4)) { image = next }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Resimdeki güneş soluklaşınca köşeli görünüyordu, bu yüzden gündüz güneşi çizilir.
    private var hasSun: Bool { picture == "hava-acik-gunduz" || picture == "hava-parcali-gunduz" }

    private var isDay: Bool { picture?.hasSuffix("gunduz") == true }

    private func still(_ image: UIImage, in size: CGSize, opacity: Double) -> some View {
        let side = max(size.width, size.height * 0.72)
        // Güneş ve ay resmin sağ üstündedir, kırpılmasın. Resmin en sağında siyah bir çizgi var, dışarıda kalsın.
        return Image(uiImage: image).resizable()
            .frame(width: side, height: side)
            .offset(x: 4)
            .frame(width: size.width, height: side, alignment: .trailing)
            .clipped()
            .mask { LinearGradient(stops: Self.fade, startPoint: .top, endPoint: .bottom) }
            .opacity(opacity)
            // Üstteki düğmelerin altında kalmasın.
            .offset(y: 40)
            .transition(.opacity)
    }

    private func stops(_ tones: SkyTones) -> [Gradient.Stop] {
        guard let middle = tones.middle else {
            return [.init(color: Color(code: tones.top), location: 0.25), .init(color: Color(code: tones.bottom), location: 1)]
        }
        return [
            .init(color: Color(code: tones.top), location: 0), .init(color: Color(code: middle), location: 0.5),
            .init(color: Color(code: tones.bottom), location: 1),
        ]
    }
}

/// Sağ üstte yuvarlak güneş ve çevresine yayılan ışığı.
private struct SunGlow: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            light([(0.5, 0), (0.22, 0.3), (0.07, 0.65), (0, 1)], width: size * 1.7)
            light([(1, 0), (1, 0.3), (0.55, 0.42), (0.2, 0.68), (0, 1)], width: size * 0.44)
        }
        .position(x: size * 0.85, y: size * 0.34)
        .transition(.opacity)
    }

    private func light(_ steps: [(Double, Double)], width: CGFloat) -> some View {
        let warm = Color(code: 0xFFF8E6)
        let stops = steps.map { Gradient.Stop(color: warm.opacity($0.0), location: $0.1) }
        return RadialGradient(stops: stops, center: .center, startRadius: 0, endRadius: width / 2)
            .frame(width: width, height: width)
    }
}

/// Havaya göre bulutların yoğunluğu ve rengi. Açık, sisli ve tozlu havada kayan bulut yoktur.
struct CloudLook: Equatable {
    let far: Double
    let near: Double
    /// 0xRRGGBB, bulutun rengi.
    let tint: UInt32
    let hasStars: Bool
    /// Arkada duran resim: güneş, ay, yağmur.
    let pictureOpacity: Double
    let still: String?

    init?(picture: String) {
        let parts = picture.split(separator: "-")
        guard parts.count >= 2 else { return nil }
        let kind = String(parts[1])
        let isDay = parts.last == "gunduz"
        let clear = isDay ? "hava-acik-gunduz" : "hava-acik-gece"
        switch kind {
        case "dogum", "batim":
            self.init(far: 0.55, near: 0.4, tint: 0xE2B4BE, hasStars: false, pictureOpacity: 0, still: nil)
        case "parcali":
            self.init(far: 0, near: isDay ? 0.55 : 0.6, tint: isDay ? 0xF4F7FB : 0x9694BE, hasStars: false, pictureOpacity: isDay ? 0.5 : 0.8, still: clear)
        case "bulutlu", "ruzgar", "buz":
            self.init(far: isDay ? 0.5 : 0.6, near: isDay ? 0.5 : 0.6, tint: isDay ? 0xE9EFF6 : 0x9694BE, hasStars: !isDay, pictureOpacity: 0, still: nil)
        case "kapali":
            self.init(far: isDay ? 0.6 : 0.85, near: isDay ? 0.5 : 0.7, tint: isDay ? 0xE1E8F0 : 0x9694BE, hasStars: !isDay, pictureOpacity: 0, still: nil)
        case "yagmur", "saganak", "simsek", "dolu", "kar", "sulukar", "tipi", "firtina":
            self.init(far: isDay ? 0.6 : 0.8, near: isDay ? 0.5 : 0.65, tint: isDay ? 0xC4D0DC : 0x788CA0, hasStars: false, pictureOpacity: 0.35, still: nil)
        default: return nil
        }
    }

    private init(far: Double, near: Double, tint: UInt32, hasStars: Bool, pictureOpacity: Double, still: String?) {
        self.far = far
        self.near = near
        self.tint = tint
        self.hasStars = hasStars
        self.pictureOpacity = pictureOpacity
        self.still = still
    }
}

/// İki bulut katmanı iPhone'un Hava Durumu'ndaki hızla sağdan sola kayar. Hareketi sistem çizer, sayfa yeniden hesaplanmaz.
private struct MovingClouds: UIViewRepresentable {
    let look: CloudLook
    let isMoving: Bool

    func makeUIView(context: Context) -> CloudView { CloudView() }

    func updateUIView(_ view: CloudView, context: Context) { view.show(look, isMoving: isMoving) }
}

private final class CloudView: UIView {
    private let stars = CALayer()
    private let far = CloudStrip(height: 0.52, speed: 0.015)
    private let near = CloudStrip(height: 0.57, speed: 0.022)
    private var look: CloudLook?
    private var isMoving = false
    private var drawnSize = CGSize.zero

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        for part in [stars, far.layer, near.layer] { layer.addSublayer(part) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) yok") }

    func show(_ next: CloudLook, isMoving moves: Bool) {
        guard next != look || moves != isMoving else { return }
        if next.tint != look?.tint { load(tint: next.tint) }
        look = next
        isMoving = moves
        far.layer.opacity = Float(next.far)
        near.layer.opacity = Float(next.near)
        stars.isHidden = !next.hasStars
        place()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != drawnSize { place() }
    }

    private func place() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if bounds.size != drawnSize {
            stars.frame = bounds
            stars.contents = Self.drawStars(in: bounds.size).cgImage
        }
        drawnSize = bounds.size
        far.place(in: bounds.size, isMoving: isMoving)
        near.place(in: bounds.size, isMoving: isMoving)
        CATransaction.commit()
    }

    private func load(tint: UInt32) {
        Task { [weak self] in
            async let back = CloudStrip.picture("bulut-uzak", tint: tint)
            async let front = CloudStrip.picture("bulut-yakin", tint: tint)
            let (farPicture, nearPicture) = await (back, front)
            guard let self, self.look?.tint == tint else { return }
            self.far.show(farPicture?.cgImage)
            self.near.show(nearPicture?.cgImage)
        }
    }

    /// Bulutların altındaki açıklıkta küçük, soluk yıldızlar. Yerleri hep aynıdır.
    private static func drawStars(in size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            var seed: UInt64 = 2027
            func next() -> Double {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Double(seed >> 40) / Double(1 << 24)
            }
            for _ in 0..<70 {
                let x = next() * size.width
                let y = (0.04 + next() * 0.5) * size.height
                let side = 0.8 + next() * 1.1
                UIColor.white.withAlphaComponent(0.15 + next() * 0.35).setFill()
                context.cgContext.fillEllipse(in: CGRect(x: x, y: y, width: side, height: side))
            }
        }
    }
}

/// Yan yana dizilen aynı doku. Kenarları birbirini tutar, bir doku boyu kayınca başa döner.
@MainActor
private final class CloudStrip {
    let layer = CALayer()
    /// Ekran yüksekliğine göre boyu, ekran genişliğine göre saniyedeki yolu.
    private let height: CGFloat
    private let speed: CGFloat
    private var picture: CGImage?

    init(height: CGFloat, speed: CGFloat) {
        self.height = height
        self.speed = speed
    }

    func show(_ next: CGImage?) {
        picture = next
        for tile in layer.sublayers ?? [] { tile.contents = next }
    }

    func place(in size: CGSize, isMoving: Bool) {
        let tall: CGFloat = size.height * height
        let wide: CGFloat = (tall * 2).rounded()
        let count = Int((size.width / wide).rounded(.up)) + 1
        layer.frame = CGRect(x: 0, y: 0, width: wide * CGFloat(count), height: tall)
        while (layer.sublayers?.count ?? 0) < count {
            let tile = CALayer()
            tile.contents = picture
            layer.addSublayer(tile)
        }
        for (index, tile) in (layer.sublayers ?? []).enumerated() {
            tile.frame = CGRect(x: wide * CGFloat(index), y: 0, width: wide, height: tall)
        }
        layer.removeAnimation(forKey: "kayma")
        guard isMoving else { return }
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = CGFloat(0)
        slide.toValue = -wide
        slide.duration = Double(wide / (size.width * speed))
        slide.repeatCount = .infinity
        slide.isRemovedOnCompletion = false
        // Sayfaya dönünce bulutlar başa sarmaz.
        slide.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: slide.duration)
        layer.add(slide, forKey: "kayma")
    }

    /// Gri doku havanın rengiyle çarpılır.
    nonisolated static func picture(_ file: String, tint: UInt32) async -> UIImage? {
        guard let url = Bundle.main.url(forResource: file, withExtension: "png"), let source = UIImage(contentsOfFile: url.path)?.cgImage,
            let canvas = CGContext(
                data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let area = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        canvas.draw(source, in: area)
        canvas.setBlendMode(.multiply)
        canvas.setFillColor(
            red: Double((tint >> 16) & 0xFF) / 255, green: Double((tint >> 8) & 0xFF) / 255, blue: Double(tint & 0xFF) / 255, alpha: 1)
        canvas.fill(area)
        canvas.setBlendMode(.destinationIn)
        canvas.draw(source, in: area)
        return canvas.makeImage().map { UIImage(cgImage: $0) }
    }
}
