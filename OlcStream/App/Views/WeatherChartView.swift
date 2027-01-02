import Charts
import StreamCore
import SwiftUI

/// Bir ölçünün seçilen gündeki saatlik çizgisi, özeti ve bir önceki günle karşılaştırması.
struct WeatherChartView: View {
    let latitude: Double
    let longitude: Double
    @State var measure: WeatherMeasure
    @State private var chart: WeatherChart?
    @State private var failed = false
    @State private var chosenDay: Date?
    @State private var chosenHour: Double?

    private static var turkish: Locale { AppLanguage.locale }

    var body: some View {
        List {
            if let chart, let index = dayIndex(chart) {
                let day = chart.days[index]
                Section {
                    dayPicker(chart, chosen: day)
                    line(day, chart)
                }
                Section(tr("Özet")) { Text(summary(day, chart)) }
                if index > 0, let now = day.summary(measure), let before = chart.days[index - 1].summary(measure) {
                    Section(tr("Önceki günle")) { comparison(now, before, day, chart) }
                }
                Section {
                } footer: {
                    Text(tr("Kaynak: Open-Meteo."))
                }
            } else if failed {
                ContentUnavailableView {
                    Label(tr("Alınamadı"), systemImage: "wifi.exclamationmark")
                } actions: {
                    Button(tr("Yeniden dene")) { Task { await load() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(measure.shownValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu(tr("Ölçü"), systemImage: measure.symbol) {
                Picker(tr("Ölçü"), selection: $measure) {
                    ForEach(WeatherMeasure.allCases) { Label($0.shownValue, systemImage: $0.symbol).tag($0) }
                }
            }
            .toggleStyle(.automatic)
        }
        .task { if chart == nil { await load() } }
    }

    private func load() async {
        failed = false
        do {
            chart = try await WeatherChart.load(latitude: latitude, longitude: longitude, http: URLSessionFetcher())
        } catch {
            failed = !Task.isCancelled
        }
    }

    // MARK: - Gün

    private func calendar(_ chart: WeatherChart) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = chart.timeZone
        return calendar
    }

    private func dayIndex(_ chart: WeatherChart) -> Int? {
        if let chosenDay, let index = chart.days.firstIndex(where: { $0.start == chosenDay }) { return index }
        return chart.days.firstIndex { calendar(chart).isDateInToday($0.start) } ?? chart.days.indices.first
    }

    private func style(_ chart: WeatherChart) -> Date.FormatStyle {
        Date.FormatStyle(locale: Self.turkish, timeZone: chart.timeZone)
    }

    private func name(_ day: WeatherChart.Day, _ chart: WeatherChart) -> String {
        let calendar = calendar(chart)
        if calendar.isDateInToday(day.start) { return tr("Bugün") }
        if calendar.isDateInYesterday(day.start) { return tr("Dün") }
        return day.start.formatted(style(chart).weekday(.wide))
    }

    private func dayPicker(_ chart: WeatherChart, chosen: WeatherChart.Day) -> some View {
        HStack(spacing: 0) {
            ForEach(chart.days) { day in
                let isChosen = day.id == chosen.id
                Button {
                    chosenDay = day.start
                    chosenHour = nil
                } label: {
                    VStack(spacing: 6) {
                        Text(day.start.formatted(style(chart).weekday(.abbreviated))).font(.caption2).foregroundStyle(.secondary)
                        Text("\(calendar(chart).component(.day, from: day.start))")
                            .font(.body.monospacedDigit().weight(isChosen ? .bold : .regular))
                            .foregroundStyle(isChosen ? Color.white : Color.primary)
                            .frame(width: 34, height: 34)
                            .background { if isChosen { Circle().fill(Color.accentColor) } }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.start.formatted(style(chart).weekday(.wide).day().month(.wide)))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .listRowSeparator(.hidden)
    }

    // MARK: - Çizgi

    /// Bugünse geçerli saat, değilse parmağın gösterdiği.
    private func shownPoint(_ day: WeatherChart.Day, _ chart: WeatherChart) -> WeatherChart.Point? {
        let points = day.points(measure)
        let calendar = calendar(chart)
        let hour = chosenHour.map { Int($0.rounded()) } ?? (calendar.isDateInToday(day.start) ? calendar.component(.hour, from: .now) : nil)
        guard let hour else { return nil }
        return points.min { abs($0.id - hour) < abs($1.id - hour) }
    }

    private func line(_ day: WeatherChart.Day, _ chart: WeatherChart) -> some View {
        let shown = shownPoint(day, chart)
        let range = range(day)
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(shown.map { measure.text($0.value) } ?? day.summary(measure).map(measure.text) ?? "–").font(.largeTitle.weight(.semibold))
                Text(shown.map { tr("\(name(day, chart)), saat \(hourText($0.id))") } ?? name(day, chart)).font(.subheadline).foregroundStyle(.secondary)
            }
            Chart {
                marks(day, floor: range.lowerBound)
                if let shown {
                    RuleMark(x: .value("Saat", shown.id)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Saat", shown.id), y: .value(measure.rawValue, shown.value)).foregroundStyle(measure.color).symbolSize(70)
                }
            }
            .chartXScale(domain: 0...23)
            .chartYScale(domain: range)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18]) { value in
                    AxisGridLine()
                    AxisValueLabel { if let hour = value.as(Int.self) { Text(hourText(hour)) } }
                }
            }
            .chartXSelection(value: $chosenHour)
            .frame(height: 220)
            if measure == .wind, !day.gusts.isEmpty {
                Text(tr("Düz çizgi rüzgâr, kesikli çizgi ani rüzgâr.")).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }

    @ChartContentBuilder
    private func marks(_ day: WeatherChart.Day, floor: Double) -> some ChartContent {
        let color = measure.color
        ForEach(day.points(measure)) { point in
            if measure == .rain {
                BarMark(x: .value("Saat", point.id), y: .value("Yağış", point.value), width: .fixed(8)).foregroundStyle(color)
            } else {
                AreaMark(x: .value("Saat", point.id), yStart: .value("Alt", floor), yEnd: .value(measure.rawValue, point.value))
                    .foregroundStyle(color.opacity(0.2))
                LineMark(x: .value("Saat", point.id), y: .value(measure.rawValue, point.value), series: .value("Çizgi", tr("ölçü")))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
        if measure == .wind {
            ForEach(day.gusts) { point in
                LineMark(x: .value("Saat", point.id), y: .value("Ani rüzgâr", point.value), series: .value("Çizgi", "ani"))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }
        }
    }

    private func hourText(_ hour: Int) -> String { hour < 10 ? "0\(hour)" : "\(hour)" }

    private func range(_ day: WeatherChart.Day) -> ClosedRange<Double> {
        let values = day.points(measure).map(\.value) + (measure == .wind ? day.gusts.map(\.value) : [])
        let (low, high) = (values.min() ?? 0, values.max() ?? 1)
        return switch measure {
        case .humidity, .clouds: 0...100
        case .uv: 0...max(11, high)
        case .rain: 0...max(2, high * 1.2)
        case .wind, .visibility: 0...max(20, high * 1.15)
        case .pressure: (low - 6)...(high + 6)
        case .temperature, .feelsLike, .dewPoint: (low - 3)...(high + 3)
        }
    }

    // MARK: - Yazılar

    private func summary(_ day: WeatherChart.Day, _ chart: WeatherChart) -> String {
        let points = day.points(measure)
        guard let low = points.min(by: { $0.value < $1.value }), let high = points.max(by: { $0.value < $1.value }),
            let main = day.summary(measure)
        else { return tr("Bu gün için bilgi yok.") }
        let day = name(day, chart)
        switch measure {
        case .rain:
            guard main >= 0.1 else { return tr("\(day) yağış görünmüyor.") }
            return tr("\(day) toplam \(measure.text(main)). En çok saat \(hourText(high.id)) civarında.")
        case .uv:
            return tr("\(day) en yüksek \(measure.text(main)), \(WeatherDetails.uvLevel(main).lowercased(with: Self.turkish)). Saat \(hourText(high.id)) civarında.")
        case .temperature, .feelsLike, .wind:
            return tr("\(day) \(measure.text(low.value)) ile \(measure.text(high.value)) arasında. En yükseği saat \(hourText(high.id)) civarında.")
        case .humidity, .dewPoint, .visibility, .pressure, .clouds:
            return tr("\(day) ortalama \(measure.text(main)), en düşük \(measure.text(low.value)), en yüksek \(measure.text(high.value)).")
        }
    }

    private func comparison(_ now: Double, _ before: Double, _ day: WeatherChart.Day, _ chart: WeatherChart) -> some View {
        let index = chart.days.firstIndex { $0.id == day.id } ?? 0
        let most = max(abs(now), abs(before), 0.1)
        let rows = [(name(day, chart), now, true), (name(chart.days[max(0, index - 1)], chart), before, false)]
        return VStack(alignment: .leading, spacing: 12) {
            Text(comparisonText(now, before))
            ForEach(rows, id: \.0) { row in
                HStack(spacing: 10) {
                    Text(row.0).font(.subheadline).frame(width: 90, alignment: .leading)
                    GeometryReader { space in
                        Capsule()
                            .fill(row.2 ? AnyShapeStyle(measure.color) : AnyShapeStyle(.secondary))
                            .frame(width: max(8, space.size.width * abs(row.1) / most))
                    }
                    .frame(height: 10)
                    Text(measure.text(row.1)).font(.subheadline.weight(.semibold).monospacedDigit()).frame(width: 80, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 6)
    }

    private func comparisonText(_ now: Double, _ before: Double) -> String {
        let what: String =
            switch measure {
            case .rain: tr("Toplam yağış")
            case .temperature, .feelsLike, .wind, .uv: tr("En yüksek değer")
            case .humidity, .dewPoint, .visibility, .pressure, .clouds: tr("Ortalama")
            }
        if measure.text(now) == measure.text(before) { return tr("\(what) önceki günle aynı.") }
        return tr("\(what) önceki günden \(now > before ? tr("yüksek") : tr("düşük")).")
    }
}

extension WeatherMeasure {
    var symbol: String {
        switch self {
        case .temperature: "thermometer.medium"
        case .feelsLike: "thermometer.variable.and.figure"
        case .rain: "umbrella"
        case .wind: "wind"
        case .humidity: "humidity"
        case .dewPoint: "drop"
        case .uv: "sun.max"
        case .visibility: "eye"
        case .pressure: "gauge.medium"
        case .clouds: "cloud"
        }
    }

    var color: Color {
        switch self {
        case .temperature, .feelsLike: .orange
        case .rain, .humidity, .dewPoint: .blue
        case .wind: .teal
        case .uv: .yellow
        case .visibility, .clouds: .gray
        case .pressure: .purple
        }
    }
}
