import Charts
import StreamCore
import SwiftUI

/// Bir yerin aylara göre ortalama sıcaklığı, yağışı ve güneşin doğup battığı saatler. Hava sayfasının altından açılır.
struct ClimateView: View {
    private enum Measure: String, CaseIterable, Identifiable {
        case temperature = "Sıcaklık"
        case rain = "Yağış"
        case sun = "Güneş"

        var id: Self { self }
    }

    /// Bir günün doğuş ve batışı, gece yarısından beri geçen saat olarak.
    private struct SunDay: Identifiable {
        var id: Int { day }
        /// Yılın kaçıncı günü.
        let day: Int
        let date: Date
        let rise: Double
        let set: Double
    }

    let latitude: Double
    let longitude: Double
    var timeZone = TimeZone.current
    @State private var climate: Climate?
    @State private var sun: [SunDay] = []
    @State private var failed = false
    @State private var measure = Measure.temperature
    @State private var selectedMonth: Double?
    @State private var selectedDay: Double?

    var body: some View {
        VStack(spacing: 18) {
            Picker("Bilgi", selection: $measure) {
                ForEach(Measure.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if measure != .sun {
                Text("Son beş yılın ortalaması. Kaynak: Open-Meteo.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .navigationTitle("Aylık ortalamalar")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if sun.isEmpty { sun = sunDays() }
            if climate == nil { await load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if measure == .sun {
            sunChart
        } else if let climate {
            if measure == .temperature { temperatures(climate.months) } else { rain(climate.months) }
        } else if failed {
            ContentUnavailableView {
                Label("Ortalamalar alınamadı", systemImage: "chart.bar")
            } actions: {
                Button("Yeniden dene") { Task { await load() } }
            }
        } else {
            ProgressView()
        }
    }

    private func temperatures(_ months: [Climate.Month]) -> some View {
        Chart {
            ForEach(months) { month in
                LineMark(x: .value("Ay", month.month), y: .value("Derece", month.high), series: .value("Çizgi", "En yüksek"))
                    .foregroundStyle(Self.warm)
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Ay", month.month), y: .value("Derece", month.high))
                    .foregroundStyle(Self.warm)
                    .annotation(position: .top, spacing: 4) { degrees(month.high, month).foregroundStyle(Self.warm) }
            }
            ForEach(months) { month in
                LineMark(x: .value("Ay", month.month), y: .value("Derece", month.low), series: .value("Çizgi", "En düşük"))
                    .foregroundStyle(.gray)
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Ay", month.month), y: .value("Derece", month.low))
                    .foregroundStyle(.gray)
                    .annotation(position: .bottom, spacing: 4) { degrees(month.low, month) }
            }
        }
        .chartXScale(domain: 0.5...12.5)
        .chartXAxis { monthAxis }
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
    }

    private func degrees(_ value: Double, _ month: Climate.Month) -> Text {
        Text(verbatim: "\(Int(value.rounded()))°").font(.caption.weight(month.month == thisMonth ? .bold : .medium))
    }

    private func rain(_ months: [Climate.Month]) -> some View {
        let chosen = months.first { $0.month == selectedMonth.map { Int($0.rounded()) } }
        let total = months.map(\.rain).reduce(0, +)
        return VStack(alignment: .leading, spacing: 10) {
            Chart {
                ForEach(months) { month in
                    AreaMark(x: .value("Ay", month.month), y: .value("Milimetre", month.rain))
                        .foregroundStyle(Self.cool.gradient)
                        .interpolationMethod(.monotone)
                }
                if let chosen {
                    RuleMark(x: .value("Ay", chosen.month)).foregroundStyle(.secondary)
                }
            }
            .chartXScale(domain: 0.5...12.5)
            .chartXAxis { monthAxis }
            .chartXSelection(value: $selectedMonth)
            Label(
                chosen.map { "\(Self.calendar.standaloneMonthSymbols[$0.month - 1]): \(Int($0.rain.rounded())) mm" }
                    ?? "Yılda \(Int(total.rounded())) mm", systemImage: "drop.fill"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Self.cool)
        }
    }

    private var sunChart: some View {
        let day = selectedDay.map { Int($0.rounded()) } ?? today
        let chosen = sun.min { abs($0.day - day) < abs($1.day - day) }
        return VStack(alignment: .leading, spacing: 10) {
            if let chosen {
                Text(chosen.date.formatted(style.day().month(.abbreviated).weekday(.abbreviated)))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(sun) { day in
                    AreaMark(x: .value("Gün", day.day), yStart: .value("Doğuş", day.rise), yEnd: .value("Batış", day.set))
                        .foregroundStyle(Self.warm.opacity(0.25))
                }
                ForEach(sun) { day in
                    LineMark(x: .value("Gün", day.day), y: .value("Saat", day.rise), series: .value("Çizgi", "Doğuş")).foregroundStyle(Self.warm)
                }
                ForEach(sun) { day in
                    LineMark(x: .value("Gün", day.day), y: .value("Saat", day.set), series: .value("Çizgi", "Batış")).foregroundStyle(.orange)
                }
                if let chosen {
                    RuleMark(x: .value("Gün", chosen.day)).foregroundStyle(.secondary)
                    PointMark(x: .value("Gün", chosen.day), y: .value("Saat", chosen.rise)).foregroundStyle(Self.warm)
                    PointMark(x: .value("Gün", chosen.day), y: .value("Saat", chosen.set)).foregroundStyle(.orange)
                }
            }
            .chartXScale(domain: 1...366)
            .chartYScale(domain: 0...24)
            .chartXAxis {
                AxisMarks(values: (0..<12).map { Double($0) * 30.5 + 15 }) { value in
                    AxisValueLabel(centered: false) {
                        if let day = value.as(Double.self) { monthName(Int(day / 30.5) + 1) }
                    }
                }
            }
            .chartYAxis { AxisMarks(values: [0, 6, 12, 18, 24]) }
            .chartXSelection(value: $selectedDay)
            if let chosen {
                HStack(spacing: 20) {
                    Label(clock(chosen.rise), systemImage: "sunrise.fill")
                    Label(clock(chosen.set), systemImage: "sunset.fill")
                    Spacer()
                    Label(length(chosen.set - chosen.rise), systemImage: "sun.max.fill")
                }
                .font(.subheadline.weight(.semibold).monospacedDigit())
            } else {
                Text("Burada güneşin doğup battığı saat hesaplanamadı.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var monthAxis: some AxisContent {
        AxisMarks(values: Array(1...12)) { value in
            AxisValueLabel(centered: false) {
                if let month = value.as(Int.self) { monthName(month) }
            }
        }
    }

    private func monthName(_ month: Int) -> some View {
        Text(Self.calendar.shortStandaloneMonthSymbols[min(12, max(1, month)) - 1])
            .font(.caption2.weight(month == thisMonth ? .bold : .regular))
            .fixedSize()
    }

    private static let warm = Color.chart(light: 0xC98500, dark: 0xF5C542)
    private static let cool = Color.chart(light: 0x257DE0, dark: 0x5DB2E6)

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "tr_TR")
        return calendar
    }()

    private var placeCalendar: Calendar {
        var calendar = Self.calendar
        calendar.timeZone = timeZone
        return calendar
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: Locale(identifier: "tr_TR"), timeZone: timeZone) }
    private var thisMonth: Int { placeCalendar.component(.month, from: .now) }
    private var today: Int { placeCalendar.ordinality(of: .day, in: .year, for: .now) ?? 1 }

    private func clock(_ hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        return String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60)
    }

    private func length(_ hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        return "\(minutes / 60) sa \(minutes % 60) dk"
    }

    /// Yılın her üç gününde bir, ayrıca bugün.
    private func sunDays() -> [SunDay] {
        let calendar = placeCalendar
        guard let year = calendar.dateInterval(of: .year, for: .now) else { return [] }
        return Set(stride(from: 1, through: 365, by: 3)).union([today]).sorted().compactMap { day in
            guard let date = calendar.date(byAdding: .day, value: day - 1, to: year.start),
                let light = Daylight(latitude: latitude, longitude: longitude, on: date.addingTimeInterval(12 * 60 * 60), timeZone: timeZone)
            else { return nil }
            let start = calendar.startOfDay(for: date)
            return SunDay(
                day: day, date: date, rise: light.sunrise.timeIntervalSince(start) / 3600, set: light.sunset.timeIntervalSince(start) / 3600)
        }
    }

    private func load() async {
        failed = false
        climate = try? await Climate.load(latitude: latitude, longitude: longitude, http: URLSessionFetcher())
        failed = climate == nil
    }
}
