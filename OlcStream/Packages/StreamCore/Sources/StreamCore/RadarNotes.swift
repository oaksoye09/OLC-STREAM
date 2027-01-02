import Foundation

/// Radar haritasının üstünde yazan kısa bilgi: yağış, rüzgâr, sis ve önümüzdeki bir günün uyarıları.
public struct RadarNote: Equatable, Sendable, Identifiable {
    public var id: String { text }
    /// SF Symbols adı.
    public let symbol: String
    public let text: String
    public let isWarning: Bool

    init(_ symbol: String, _ text: String, isWarning: Bool = false) {
        (self.symbol, self.text, self.isWarning) = (symbol, text, isWarning)
    }

    /// - Parameters:
    ///   - isDry: Radarın son karesinde yakında yağış yok. Kare alınamadıysa boştur.
    ///   - time: Saati yazar, "yarın 07:00" gibi.
    public static func list(
        weather: Weather?, details: WeatherDetails?, isDry: Bool?, now: Date = .now, time: (Date) -> String
    ) -> [RadarNote] {
        var notes: [RadarNote] = []
        let isWet = weather?.isWet == true
        if let weather, isWet {
            notes.append(RadarNote(weather.symbol, tr("Şu an \(weather.summary.lowercased(with: AppLanguage.locale))")))
        } else if let isDry {
            notes.append(isDry ? RadarNote("checkmark.circle.fill", tr("Şu an yakınında yağış yok")) : RadarNote("cloud.rain.fill", tr("Yakınında yağış var")))
        }
        guard let details else { return notes }
        if !isWet, let next = details.hours.first(where: { $0.start > now && $0.weather.isWet }) {
            notes.append(RadarNote(next.weather.symbol, "\(next.weather.summary), \(time(next.start))"))
        }
        let warnings = details.warnings
        for warning in warnings {
            let start = warning.start > now ? time(warning.start) : tr("şu an")
            let text = ["\(warning.kind.title), \(start)", warning.measure].compactMap { $0 }.joined(separator: " · ")
            notes.append(RadarNote(warning.kind.symbol, text, isWarning: true))
        }
        let kinds = Set(warnings.map(\.kind))
        if let wind = details.wind {
            let speed = tr("Rüzgâr saatte \(Int(wind.rounded())) km")
            notes.append(RadarNote("wind", [speed, details.windDirection.map { tr("yönü \($0.lowercased(with: AppLanguage.locale))") }].compactMap { $0 }.joined(separator: ", ")))
        }
        let snows = details.hours.contains { (71...77).contains($0.weather.code) || [85, 86].contains($0.weather.code) }
        let absent = [
            kinds.isDisjoint(with: [.storm, .thunder]) ? tr("fırtına") : nil, kinds.contains(.hail) ? nil : tr("dolu"), snows ? nil : tr("kar"), kinds.contains(.fog) ? nil : tr("sis"),
        ].compactMap { $0 }
        if !details.hours.isEmpty, !absent.isEmpty {
            let names = absent.count > 1 ? tr("\(absent.dropLast().joined(separator: ", ")) ve \(absent[absent.count - 1])") : absent[0]
            notes.append(RadarNote("checkmark.shield.fill", tr("24 saat içinde \(names) beklenmiyor")))
        }
        return notes
    }
}
