import Foundation

/// En yakın denizin saat saat yüksekliği (Open-Meteo Marine). Gelgitin yanında rüzgâr ve basıncın etkisi de içindedir.
public struct Tide: Equatable, Sendable {
    public struct Point: Equatable, Sendable, Identifiable {
        public var id: Date { date }
        public let date: Date
        /// Ortalama deniz yüzeyine göre, metre.
        public let height: Double
    }

    /// Denizin en çok yükseldiği veya alçaldığı an.
    public struct Turn: Equatable, Sendable, Identifiable {
        public var id: Date { date }
        public let date: Date
        public let height: Double
        public let isHigh: Bool
    }

    public let points: [Point]
    public let turns: [Turn]
    /// Sorulan yere uzaklığı, kilometre.
    public let distance: Double

    init(points: [Point], distance: Double) {
        self.points = points
        self.distance = distance
        turns = Self.turns(in: points)
    }

    public func height(at date: Date) -> Double? {
        guard let after = points.firstIndex(where: { $0.date >= date }) else { return nil }
        guard after > 0 else { return points[0].date == date ? points[0].height : nil }
        let (start, end) = (points[after - 1], points[after])
        let part = date.timeIntervalSince(start.date) / end.date.timeIntervalSince(start.date)
        return start.height + (end.height - start.height) * part
    }

    public func next(after date: Date) -> Turn? { turns.first { $0.date > date } }

    public func isRising(at date: Date) -> Bool? { next(after: date)?.isHigh }

    /// Verilen aralıktaki saatler.
    public func points(from start: Date, hours: Int) -> [Point] {
        points.filter { $0.date >= start && $0.date <= start.addingTimeInterval(Double(hours) * 3600) }
    }

    private static func turns(in points: [Point]) -> [Turn] {
        guard points.count > 2 else { return [] }
        return (1..<points.count - 1).compactMap { index in
            let (before, now, after) = (points[index - 1].height, points[index].height, points[index + 1].height)
            let isHigh = now > before && now >= after
            guard isHigh || (now < before && now <= after) else { return nil }
            // Tepe iki saatin arasında olabilir, üç noktadan geçen eğrinin tepesi alınır.
            let bend = before - 2 * now + after
            let shift = bend == 0 ? 0 : (before - after) / (2 * bend)
            return Turn(
                date: points[index].date.addingTimeInterval(shift * 3600), height: now - (before - after) * shift / 4, isHigh: isHigh)
        }
    }

    // MARK: - Yükleme

    /// Yerin kendisi ve çevresinde büyüyen halkalar. Karadaki noktalar boş gelir, en yakın dolu nokta denizdir.
    static func spots(latitude: Double, longitude: Double) -> [(latitude: Double, longitude: Double)] {
        let width = max(0.2, cos(latitude * .pi / 180))
        let rings = [0.1, 0.25, 0.5, 1, 1.6].flatMap { reach in
            (0..<8).map { side in
                let angle = Double(side) * .pi / 4
                return (latitude: latitude + reach * cos(angle), longitude: longitude + reach * sin(angle) / width)
            }
        }
        return [(latitude, longitude)] + rings.filter { abs($0.latitude) < 90 && abs($0.longitude) <= 180 }
    }

    /// Yakında (yaklaşık 180 kilometre) deniz yoksa boştur.
    public static func load(latitude: Double, longitude: Double, http: any HTTPFetching) async throws -> Tide? {
        let spots = spots(latitude: latitude, longitude: longitude)
        func list(_ values: [Double]) -> String { values.map { String(($0 * 100).rounded() / 100) }.joined(separator: ",") }
        var parts = URLComponents(string: "https://marine-api.open-meteo.com/v1/marine")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: list(spots.map(\.latitude))),
            URLQueryItem(name: "longitude", value: list(spots.map(\.longitude))),
            URLQueryItem(name: "hourly", value: "sea_level_height_msl"),
            URLQueryItem(name: "forecast_days", value: "3"), URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        let seas = try read(await http.data(for: HTTPRequest(url: parts.url!)))
        guard seas.count == spots.count else { throw URLError(.cannotParseResponse) }
        // Halkalar yakından uzağa sıralıdır.
        guard let found = seas.firstIndex(where: { !$0.isEmpty }) else { return nil }
        let spot = spots[found]
        let across = (spot.longitude - longitude) * cos(latitude * .pi / 180)
        return Tide(points: seas[found], distance: hypot(spot.latitude - latitude, across) * 111.2)
    }

    static func read(_ data: Data) throws -> [[Point]] {
        let decoder = JSONDecoder()
        let answers = try (try? decoder.decode([Answer].self, from: data)) ?? [decoder.decode(Answer.self, from: data)]
        return answers.map { answer in
            zip(answer.hourly.time, answer.hourly.sea_level_height_msl).compactMap { time, height in
                height.map { Point(date: Date(timeIntervalSince1970: time), height: $0) }
            }
        }
    }

    private struct Answer: Decodable {
        struct Hours: Decodable {
            let time: [TimeInterval]
            let sea_level_height_msl: [Double?]
        }
        let hourly: Hours
    }
}
