import Charts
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
    /// Parmağın gezdirildiği gün. Paylaşılan resimde yoktur, orada bugün vurgulanır.
    var chosen: Binding<Int>?
    @State private var touched: Double?

    private var shown: Int { min(max(0, chosen?.wrappedValue ?? 0), max(0, items.count - 1)) }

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
                        .fontWeight(index == shown ? .bold : .regular)
                        .foregroundStyle(index == shown ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .font(.caption).lineLimit(1).minimumScaleFactor(0.7)
        }
        .background(alignment: .leading) {
            // Seçilen günün sütunu, başta bugün.
            GeometryReader { space in
                let width = space.size.width / CGFloat(max(1, items.count))
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                    .frame(width: width, height: space.size.height + 8)
                    .offset(x: width * CGFloat(shown), y: -4)
                    .animation(.snappy(duration: 0.2), value: shown)
            }
        }
        .overlay { if chosen != nil { touchArea } }
        .sensoryFeedback(.selection, trigger: shown)
        .accessibilityElement(children: .combine)
    }

    /// Boş bir grafik: parmağı izlemeyi sayfanın kaydırmasını bozmadan yapar.
    private var touchArea: some View {
        GeometryReader { space in
            Chart { RuleMark(x: .value("Gün", 0.0)).foregroundStyle(.clear) }
                .chartXScale(domain: 0.0...Double(max(1, items.count)))
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartXSelection(value: $touched)
                .contentShape(.rect)
                .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                    choose(Double(tap.location.x / max(1, space.size.width)) * Double(items.count))
                })
        }
        // Parmak kalkınca son gün seçili kalır.
        .onChange(of: touched) { _, place in if let place { choose(place) } }
    }

    private func choose(_ place: Double) {
        chosen?.wrappedValue = min(max(0, Int(place)), max(0, items.count - 1))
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
            box(tr("Saatlik tahmin")) {
                VStack(spacing: 6) {
                    TemperatureLine(points: hours, fontSize: 14, isColored: true).frame(height: 120)
                    HStack(spacing: 0) {
                        ForEach(Array(hourLabels.enumerated()), id: \.offset) { Text($0.element).frame(maxWidth: .infinity) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            box(tr("10 günlük tahmin")) { DayLines(items: days, isColored: true) }
            Text(tr("Olc Stream · Tahmin: \(source)")).font(.footnote).foregroundStyle(.secondary)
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
