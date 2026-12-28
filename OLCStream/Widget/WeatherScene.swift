import StreamCore
import SwiftUI

/// Zemindeki çizim: yağmurda damlalar, karda kar taneleri, açıkta güneş veya ay ve yıldızlar.
/// Widget hareketli olamaz, çizim durağandır. Yazılar solda okunaklı kalsın diye güneş ve ay sağ üsttedir.
struct WeatherScene: View {
    let weather: Weather

    var body: some View {
        Canvas { context, size in
            switch weather.code {
            case 0:
                if weather.isDay { sun(context, size) } else { night(context, size) }
            case 1, 2:
                if weather.isDay { sun(context, size) } else { night(context, size) }
                clouds(context, size, opacity: 0.22)
            case 45, 48: fog(context, size)
            case 51...57:
                clouds(context, size, opacity: 0.14)
                rain(context, size, count: 26, length: 0.05)
            case 61...67, 80...82:
                clouds(context, size, opacity: 0.14)
                rain(context, size, count: 60, length: 0.1)
            case 71...77, 85, 86: snow(context, size)
            case 95...99:
                clouds(context, size, opacity: 0.14)
                rain(context, size, count: 45, length: 0.1)
                lightning(context, size)
            default: clouds(context, size, opacity: 0.18)
            }
        }
        .accessibilityHidden(true)
    }

    /// Her çizimde aynı kalan dağınık noktalar, 0 ile 1 arasında.
    private func points(_ count: Int) -> [(x: Double, y: Double, size: Double)] {
        (1...count).map { index in
            func part(_ step: Double) -> Double {
                let value = sin(Double(index) * step) * 43_758.5453
                return value - value.rounded(.down)
            }
            return (part(12.9898), part(78.233), part(37.719))
        }
    }

    private func circle(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private func sun(_ context: GraphicsContext, _ size: CGSize) {
        let side = min(size.width, size.height)
        let center = CGPoint(x: size.width - side * 0.18, y: side * 0.16)
        context.fill(
            circle(center.x, center.y, side * 0.75),
            with: .radialGradient(
                Gradient(colors: [.yellow.opacity(0.55), .orange.opacity(0.18), .clear]), center: center, startRadius: side * 0.1,
                endRadius: side * 0.75))
        context.fill(circle(center.x, center.y, side * 0.17), with: .color(Color(red: 1, green: 0.83, blue: 0.3)))
    }

    private func night(_ context: GraphicsContext, _ size: CGSize) {
        let side = min(size.width, size.height)
        for star in points(34) {
            context.fill(
                circle(star.x * size.width, star.y * size.height, 0.5 + star.size), with: .color(.white.opacity(0.25 + star.size * 0.5)))
        }
        let moon = circle(size.width - side * 0.2, side * 0.2, side * 0.13)
        let shadow = circle(size.width - side * 0.26, side * 0.16, side * 0.12)
        context.fill(moon.subtracting(shadow), with: .color(Color(red: 1, green: 0.95, blue: 0.8)))
    }

    private func clouds(_ context: GraphicsContext, _ size: CGSize, opacity: Double) {
        let side = min(size.width, size.height)
        for (x, y, scale) in [(0.92, 0.3, 1.0), (0.55, 0.12, 0.7)] {
            let (x, y, unit) = (x * size.width, y * size.height, side * 0.2 * scale)
            let cloud = circle(x, y, unit)
                .union(circle(x - unit * 1.1, y + unit * 0.35, unit * 0.7))
                .union(circle(x + unit * 1.1, y + unit * 0.3, unit * 0.75))
                .union(Path(roundedRect: CGRect(x: x - unit * 1.8, y: y + unit * 0.2, width: unit * 3.6, height: unit * 0.85), cornerRadius: unit * 0.42))
            context.fill(cloud, with: .color(.white.opacity(opacity)))
        }
    }

    private func rain(_ context: GraphicsContext, _ size: CGSize, count: Int, length: Double) {
        let length = min(size.width, size.height) * length
        for drop in points(count) {
            let start = CGPoint(x: drop.x * size.width, y: drop.y * size.height)
            var path = Path()
            path.move(to: start)
            path.addLine(to: CGPoint(x: start.x - length * 0.3, y: start.y + length))
            context.stroke(path, with: .color(.white.opacity(0.18 + drop.size * 0.22)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }

    private func snow(_ context: GraphicsContext, _ size: CGSize) {
        for flake in points(48) {
            context.fill(
                circle(flake.x * size.width, flake.y * size.height, 1 + flake.size * 2.5), with: .color(.white.opacity(0.3 + flake.size * 0.4)))
        }
    }

    private func fog(_ context: GraphicsContext, _ size: CGSize) {
        for (index, y) in [0.12, 0.3, 0.48, 0.66, 0.84].enumerated() {
            let band = CGRect(
                x: index.isMultiple(of: 2) ? size.width * 0.25 : -10, y: y * size.height, width: size.width * 0.8, height: size.height * 0.07)
            context.fill(Path(roundedRect: band, cornerRadius: band.height / 2), with: .color(.white.opacity(0.13)))
        }
    }

    private func lightning(_ context: GraphicsContext, _ size: CGSize) {
        let side = min(size.width, size.height)
        let (left, top) = (size.width - side * 0.34, side * 0.26)
        var bolt = Path()
        bolt.addLines(
            [(0.12, 0), (0, 0.2), (0.08, 0.2), (0.03, 0.38), (0.2, 0.14), (0.11, 0.14), (0.18, 0)]
                .map { CGPoint(x: left + $0.0 * side, y: top + $0.1 * side) })
        bolt.closeSubpath()
        context.fill(bolt, with: .color(Color(red: 1, green: 0.85, blue: 0.35)))
    }
}
