import Charts
import StreamCore
import SwiftUI

/// Bir yerin aylara göre ortalama sıcaklığı, yağışı ve güneşi.
struct ClimateView: View {
    private enum Measure: String, CaseIterable, Identifiable {
        case temperature = "Sıcaklık"
        case rain = "Yağış"
        case sun = "Güneş"

        var id: Self { self }

        var unit: String {
            switch self {
            case .temperature: "En düşük ve en yüksek, derece"
            case .rain: "Ayda toplam, milimetre"
            case .sun: "Günde ortalama, saat"
            }
        }

        var color: Color {
            switch self {
            case .temperature: .chart(light: 0xF47230, dark: 0xE76624)
            case .rain: .chart(light: 0x257DE0, dark: 0x338CED)
            case .sun: .chart(light: 0xC98500, dark: 0xD99A1C)
            }
        }
    }

    let latitude: Double
    let longitude: Double
    @State private var climate: Climate?
    @State private var failed = false
    @State private var measure = Measure.temperature
    @State private var selected: String?

    var body: some View {
        List {
            if let climate {
                Section {
                    Picker("Bilgi", selection: $measure) {
                        ForEach(Measure.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    VStack(alignment: .leading, spacing: 8) {
                        let month = climate.months.first { Self.name($0) == selected }
                        Text(month.map { "\(Self.fullName($0)): \(text($0))" } ?? measure.unit)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        chart(climate.months)
                    }
                    .padding(.vertical, 6)
                }
                Section("Aylar") {
                    ForEach(climate.months) { month in
                        LabeledContent(Self.fullName(month), value: text(month)).monospacedDigit()
                    }
                }
                Section {
                } footer: {
                    Text("Son beş yılın ortalaması. Kaynak: Open-Meteo.")
                }
            }
        }
        .overlay {
            if climate == nil {
                if failed {
                    ContentUnavailableView {
                        Label("Ortalamalar alınamadı", systemImage: "chart.bar")
                    } actions: {
                        Button("Yeniden dene") { Task { await load() } }
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .navigationTitle("Aylık ortalamalar")
        .navigationBarTitleDisplayMode(.inline)
        .task { if climate == nil { await load() } }
    }

    private func chart(_ months: [Climate.Month]) -> some View {
        Chart(months) { month in
            let name = Self.name(month)
            let (start, end) = range(month)
            BarMark(x: .value("Ay", name), yStart: .value("Başlangıç", start), yEnd: .value(measure.rawValue, end), width: .ratio(0.55))
                .foregroundStyle(measure.color)
                .cornerRadius(4)
                .opacity(selected == nil || selected == name ? 1 : 0.4)
        }
        .chartXSelection(value: $selected)
        .frame(height: 220)
    }

    private func range(_ month: Climate.Month) -> (Double, Double) {
        switch measure {
        case .temperature: (month.low, month.high)
        case .rain: (0, month.rain)
        case .sun: (0, month.sun)
        }
    }

    private func text(_ month: Climate.Month) -> String {
        switch measure {
        case .temperature: "\(Int(month.low.rounded()))° / \(Int(month.high.rounded()))°"
        case .rain: "\(Int(month.rain.rounded())) mm"
        case .sun: "\(month.sun.formatted(.number.precision(.fractionLength(1)))) saat"
        }
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "tr_TR")
        return calendar
    }()

    private static func name(_ month: Climate.Month) -> String { calendar.shortStandaloneMonthSymbols[month.month - 1] }
    private static func fullName(_ month: Climate.Month) -> String { calendar.standaloneMonthSymbols[month.month - 1] }

    private func load() async {
        failed = false
        climate = try? await Climate.load(latitude: latitude, longitude: longitude, http: URLSessionFetcher())
        failed = climate == nil
    }
}
