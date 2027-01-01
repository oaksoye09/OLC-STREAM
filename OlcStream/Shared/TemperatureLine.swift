import SwiftUI

/// Sıcaklıkları birleştiren çizgi, her noktada havanın simgesi. Uygulama ve widget birlikte kullanır.
struct TemperatureLine: View {
    struct Point {
        let temperature: Double
        let symbol: String
        var note: String?
        /// Verilirse yalnızca bu sıcaklığın rengi.
        var color: Color?
    }

    let points: [Point]
    /// Birden fazla çizgi aynı ölçekte dursun diye dışarıdan verilir.
    var range: ClosedRange<Double>?
    var noteColor = Color.cyan
    var fontSize: CGFloat = 13
    /// Sıcaklık simgenin altında yazılır.
    var isTextBelow = false
    /// Verilirse çizgi ve sıcaklıklar bu renkte olur.
    var lineColor: Color?
    /// Güneş sarı, yağmur mavi görünür. Açık zeminde beyaz bulut seçilmez, orada kullanılmaz.
    var isColored = false

    var body: some View {
        GeometryReader { space in
            let size = fittingSize(in: space.size)
            let places = places(in: space.size, fontSize: size)
            ForEach(Array(places.enumerated()).dropLast(), id: \.offset) { index, place in
                segment(from: place, to: places[index + 1], fontSize: size)
            }
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                mark(point, fontSize: size).position(places[index])
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Renk verilmezse bulunduğu yerin yazı rengi geçerlidir, widget'ta beyazdır.
    private var tint: AnyShapeStyle { lineColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(HierarchicalShapeStyle.primary) }

    /// Dar yerde yazılar birbirine ve alttaki satıra değmesin diye küçülür.
    private func fittingSize(in space: CGSize) -> CGFloat {
        let step = space.width / CGFloat(max(1, points.count))
        let longest = points.map { "\(Int($0.temperature.rounded()))°".count }.max() ?? 3
        let hasNote = points.contains { $0.note != nil }
        let letters = max(CGFloat(longest) * 0.66, hasNote ? 2.5 : 0)
        let rows: CGFloat = hasNote && !isTextBelow ? 4.1 : 3
        return max(7, min(fontSize, step / letters, space.height / rows))
    }

    private func places(in size: CGSize, fontSize: CGFloat) -> [CGPoint] {
        let temperatures = points.map(\.temperature)
        let low = range?.lowerBound ?? temperatures.min() ?? 0
        let high = range?.upperBound ?? temperatures.max() ?? 1
        let step = size.width / CGFloat(max(1, points.count))
        // Yazılar kenardan taşmasın.
        let top = isTextBelow ? fontSize : fontSize * 2.2
        let bottom = isTextBelow || points.contains { $0.note != nil } ? fontSize * 2.4 : fontSize
        let height = max(1, size.height - top - bottom)
        return temperatures.enumerated().map { index, temperature in
            let part = high > low ? (temperature - low) / (high - low) : 0.5
            return CGPoint(x: step * (CGFloat(index) + 0.5), y: top + height * CGFloat(1 - part))
        }
    }

    /// Çizgi simgelerin altına girmez, aralarında kalır.
    private func segment(from start: CGPoint, to end: CGPoint, fontSize: CGFloat) -> some View {
        let length = max(1, hypot(end.x - start.x, end.y - start.y))
        let gap = min(fontSize, length * 0.4) / length
        return Path { path in
            path.move(to: CGPoint(x: start.x + (end.x - start.x) * gap, y: start.y + (end.y - start.y) * gap))
            path.addLine(to: CGPoint(x: end.x - (end.x - start.x) * gap, y: end.y - (end.y - start.y) * gap))
        }
        .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .opacity(lineColor == nil ? 0.45 : 0.9)
        .accessibilityHidden(true)
    }

    private func mark(_ point: Point, fontSize: CGFloat) -> some View {
        Image(systemName: point.symbol)
            .font(.system(size: fontSize * 1.1))
            .symbolRenderingMode(isColored ? .multicolor : .monochrome)
            .accessibilityHidden(true)
            .overlay(alignment: .top) {
                if !isTextBelow { text("\(Int(point.temperature.rounded()))°", size: fontSize).foregroundStyle(point.color.map { AnyShapeStyle($0) } ?? tint).offset(y: -fontSize * 1.45) }
            }
            .overlay(alignment: .bottom) {
                if isTextBelow {
                    text("\(Int(point.temperature.rounded()))°", size: fontSize).offset(y: fontSize * 1.45)
                } else if let note = point.note {
                    text(note, size: fontSize * 0.85).foregroundStyle(noteColor).offset(y: fontSize * 1.2)
                }
            }
    }

    private func text(_ text: String, size: CGFloat) -> some View {
        Text(verbatim: text).font(.system(size: size, weight: .semibold)).monospacedDigit().fixedSize()
    }
}
