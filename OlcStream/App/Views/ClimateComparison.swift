import Charts
import StreamCore
import SwiftUI

/// İki şehrin aylık ortalamaları aynı grafikte. Altındaki satırlar hem renkleri hem seçilen ayın değerlerini gösterir.
struct ClimateComparison: View {
    struct City: Identifiable {
        /// 0 bulunulan yer, 1 karşılaştırılan.
        let id: Int
        let name: String
        let months: [Climate.Month]
        let sun: [ClimateView.SunDay]

        var color: Color { id == 0 ? Color.chart(light: 0xC98500, dark: 0xCC9C2A) : Color.chart(light: 0x257DE0, dark: 0x4FA0DC) }
    }

    let cities: [City]
    let measure: ClimateView.Measure
    let thisMonth: Int
    let today: Int
    @State private var selectedMonth: Double?
    @State private var selectedDay: Double?

    private var month: Int { min(12, max(1, selectedMonth.map { Int($0.rounded()) } ?? thisMonth)) }
    private var day: Int { selectedDay.map { Int($0.rounded()) } ?? today }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(heading).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            switch measure {
            case .temperature: temperatures
            case .rain: rain
            case .sun: sun
            }
            ForEach(cities) { row($0) }
        }
    }

    private var heading: String {
        if measure == .sun, let date = cities.first.flatMap({ sunDay(of: $0) })?.date {
            return date.formatted(Date.FormatStyle(locale: AppLanguage.locale).day().month(.wide))
        }
        return ClimateView.calendar.standaloneMonthSymbols[month - 1]
    }

    private func row(_ city: City) -> some View {
        HStack(spacing: 8) {
            Circle().fill(city.color).frame(width: 10, height: 10)
            Text(city.name).lineLimit(1)
            Spacer()
            Text(value(of: city)).monospacedDigit()
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityElement(children: .combine)
    }

    private func value(of city: City) -> String {
        if measure == .sun {
            guard let day = sunDay(of: city) else { return tr("Güneş doğup batmıyor") }
            return "\(ClimateView.clock(day.rise)) / \(ClimateView.clock(day.set)), \(ClimateView.length(day.set - day.rise))"
        }
        guard let chosen = city.months.first(where: { $0.month == month }) else { return tr("Bilinmiyor") }
        if measure == .rain { return tr("\(Int(chosen.rain.rounded())) mm") }
        return "\(Int(chosen.low.rounded()))° / \(Int(chosen.high.rounded()))°"
    }

    /// Kutuplara yakın yerlerde bazı günler listede yoktur, uzaktaki gün gösterilmez.
    private func sunDay(of city: City) -> ClimateView.SunDay? {
        city.sun.min { abs($0.day - day) < abs($1.day - day) }.flatMap { abs($0.day - day) <= 3 ? $0 : nil }
    }

    private var temperatures: some View {
        Chart {
            ForEach(cities) { city in
                ForEach(city.months) { month in
                    line(month.month, month.high, city, tr("yüksek"))
                }
                ForEach(city.months) { month in
                    line(month.month, month.low, city, tr("düşük")).lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
                }
            }
            RuleMark(x: .value("Ay", month)).foregroundStyle(.gray).lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartXScale(domain: 0.5...12.5)
        .chartXAxis { ClimateView.monthAxis(thisMonth) }
        .chartXSelection(value: $selectedMonth)
    }

    private var rain: some View {
        Chart {
            ForEach(cities) { city in
                ForEach(city.months) { month in
                    line(month.month, month.rain, city, tr("yağış"))
                }
            }
            RuleMark(x: .value("Ay", month)).foregroundStyle(.gray).lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartXScale(domain: 0.5...12.5)
        .chartXAxis { ClimateView.monthAxis(thisMonth) }
        .chartXSelection(value: $selectedMonth)
    }

    private var sun: some View {
        Chart {
            ForEach(cities) { city in
                ForEach(city.sun) { day in
                    line(day.day, day.rise, city, tr("doğuş"))
                }
                ForEach(city.sun) { day in
                    line(day.day, day.set, city, tr("batış"))
                }
            }
            RuleMark(x: .value("Gün", day)).foregroundStyle(.gray).lineStyle(StrokeStyle(lineWidth: 1))
        }
        .chartXScale(domain: 1...366)
        .chartYScale(domain: 0...24)
        .chartXAxis { ClimateView.yearAxis(thisMonth) }
        .chartYAxis { AxisMarks(values: [0, 6, 12, 18, 24]) }
        .chartXSelection(value: $selectedDay)
    }

    private func line(_ x: Int, _ y: Double, _ city: City, _ name: String) -> some ChartContent {
        LineMark(x: .value("Zaman", x), y: .value("Değer", y), series: .value("Çizgi", "\(city.id) \(name)"))
            .foregroundStyle(city.color)
            .interpolationMethod(.monotone)
    }
}

/// Karşılaştırılacak şehrin seçimi: Şehirler listesindekiler, birkaç büyük şehir ve arama.
struct ClimatePlacePicker: View {
    let current: String
    let choose: (WeatherModel.Place) -> Void
    @Environment(WeatherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isSearching = false
    @State private var notFound = false

    private static let usual = [
        WeatherModel.Place(name: tr("İstanbul"), latitude: 41.01, longitude: 28.98),
        WeatherModel.Place(name: tr("Ankara"), latitude: 39.93, longitude: 32.86),
        WeatherModel.Place(name: tr("İzmir"), latitude: 38.42, longitude: 27.14),
        WeatherModel.Place(name: tr("Antalya"), latitude: 36.9, longitude: 30.7),
        WeatherModel.Place(name: tr("Erzurum"), latitude: 39.9, longitude: 41.27),
        WeatherModel.Place(name: tr("Berlin"), latitude: 52.52, longitude: 13.4),
        WeatherModel.Place(name: tr("Londra"), latitude: 51.51, longitude: -0.13),
    ]

    private var places: [WeatherModel.Place] {
        let own = model.places.filter { $0.name != current }
        return own + Self.usual.filter { city in city.name != current && !own.contains { $0.name == city.name } }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(tr("Şehir veya ilçe yaz"), text: $text).autocorrectionDisabled().submitLabel(.search).onSubmit(search)
                        if isSearching {
                            ProgressView()
                        } else {
                            Button(tr("Bul"), action: search).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    if notFound { Text(tr("Bu yer bulunamadı.")).font(.footnote).foregroundStyle(.red) }
                }
                Section {
                    ForEach(places) { place in
                        Button(place.name) { pick(place) }.foregroundStyle(Color.primary)
                    }
                }
            }
            .navigationTitle(tr("\(current) ile karşılaştır"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Kapat"), systemImage: "xmark") { dismiss() } }
        }
    }

    private func pick(_ place: WeatherModel.Place) {
        choose(place)
        dismiss()
    }

    private func search() {
        let name = text.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isSearching else { return }
        isSearching = true
        notFound = false
        Task {
            if let found = await model.findPlace(name) { pick(found) } else { notFound = true }
            isSearching = false
        }
    }
}
