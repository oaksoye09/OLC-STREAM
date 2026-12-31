import StreamCore
import SwiftUI

/// On günün gündüz ve gece sıcaklıkları, üst üste iki çizgi.
struct DayLines: View {
    struct Item {
        let label: String
        let high: Double
        let low: Double
        let day: Weather
        let night: Weather
    }

    let items: [Item]
    let isColored: Bool

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 0) {
                TemperatureLine(
                    points: items.map { .init(temperature: $0.high, symbol: $0.day.symbol) }, fontSize: 13,
                    lineColor: isColored ? .yellow : .orange, isColored: isColored)
                TemperatureLine(
                    points: items.map { .init(temperature: $0.low, symbol: $0.night.symbol) }, fontSize: 13, isTextBelow: true,
                    isColored: isColored)
            }
            .frame(height: 190)
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    Text(item.label)
                        .fontWeight(index == 0 ? .bold : .regular)
                        .foregroundStyle(index == 0 ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.caption).lineLimit(1).minimumScaleFactor(0.7)
        }
        .background(alignment: .leading) {
            // Bugünün sütunu.
            GeometryReader { space in
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                    .frame(width: space.size.width / CGFloat(max(1, items.count)), height: space.size.height + 8).offset(y: -4)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Paylaşılan hava resmi. Ekrandaki kartların kaydırmasız hali.
struct WeatherShareCard<Header: View>: View {
    let hours: [TemperatureLine.Point]
    let hourLabels: [String]
    let days: [DayLines.Item]
    let source: String
    @ViewBuilder let header: Header

    var body: some View {
        VStack(spacing: 14) {
            header.clipShape(.rect(cornerRadius: 28))
            box("Saatlik tahmin") {
                VStack(spacing: 6) {
                    TemperatureLine(points: hours, fontSize: 14, isColored: true).frame(height: 120)
                    HStack(spacing: 0) {
                        ForEach(Array(hourLabels.enumerated()), id: \.offset) { Text($0.element).frame(maxWidth: .infinity) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            box("10 günlük tahmin") { DayLines(items: days, isColored: true) }
            Text("Olc Stream · Tahmin: \(source)").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 400)
        .background(Color(red: 0.05, green: 0.07, blue: 0.14))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private func box(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
        .padding(14)
        .background(.black.opacity(0.55), in: .rect(cornerRadius: 24))
    }
}
