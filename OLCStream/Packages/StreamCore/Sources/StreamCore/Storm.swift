import Foundation

/// Kasırga, tayfun veya siklon (GDACS, Avrupa Komisyonu ve Birleşmiş Milletler'in ortak afet uyarı servisi).
public struct Storm: Equatable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let isActive: Bool
    public let end: Date?
    /// Ömrü boyunca ölçülen en yüksek rüzgâr, saatte kilometre.
    public let wind: Double?
    public let latitude: Double
    public let longitude: Double
    let path: URL?

    /// Önce sürenler, en kuvvetlisi başta. Süren yoksa en son biten.
    public static func latest(now: Date = .now, http: any HTTPFetching) async throws -> [Storm] {
        let day = Date.ISO8601FormatStyle().year().month().day()
        var parts = URLComponents(string: "https://www.gdacs.org/gdacsapi/api/events/geteventlist/SEARCH")!
        parts.queryItems = [
            URLQueryItem(name: "eventlist", value: "TC"),
            URLQueryItem(name: "fromDate", value: now.addingTimeInterval(-30 * 86_400).formatted(day)),
            URLQueryItem(name: "toDate", value: now.addingTimeInterval(86_400).formatted(day)),
            URLQueryItem(name: "alertlevel", value: "Green;Orange;Red"),
        ]
        return try read(await http.data(for: HTTPRequest(url: parts.url!)))
    }

    static func read(_ data: Data) throws -> [Storm] {
        let storms = try JSONDecoder().decode(List.self, from: data).features.compactMap { feature -> Storm? in
            let facts = feature.properties
            guard facts.eventtype == "TC", let spot = feature.geometry.coordinates, spot.count >= 2 else { return nil }
            return Storm(
                id: facts.eventid, name: shortName(facts.name ?? facts.eventname ?? ""), isActive: facts.iscurrent?.lowercased() == "true",
                end: facts.todate.flatMap { try? Date($0 + "Z", strategy: .iso8601) }, wind: facts.severitydata?.severity,
                latitude: spot[1], longitude: spot[0], path: facts.url?.geometry.flatMap(URL.init(string:)))
        }
        let active = storms.filter(\.isActive).sorted { ($0.wind ?? 0) > ($1.wind ?? 0) }
        if !active.isEmpty { return active }
        return storms.max { ($0.end ?? .distantPast) < ($1.end ?? .distantPast) }.map { [$0] } ?? []
    }

    /// "Tropical Cyclone ZITA-26" yerine "Zita".
    static func shortName(_ name: String) -> String {
        let last = name.split(separator: " ").last.map(String.init) ?? name
        let word = last.split(separator: "-").dropLast(last.contains("-") ? 1 : 0).joined(separator: "-")
        return word.isEmpty ? last : word.lowercased().capitalized
    }

    private struct List: Decodable {
        struct Feature: Decodable {
            let properties: Facts
            let geometry: Spot
        }
        struct Spot: Decodable { let coordinates: [Double]? }
        struct Facts: Decodable {
            struct Links: Decodable { let geometry: String? }
            struct Severity: Decodable { let severity: Double? }
            let eventtype: String
            let eventid: Int
            let name, eventname, iscurrent, todate: String?
            let url: Links?
            let severitydata: Severity?
        }
        let features: [Feature]
    }

    // MARK: - Yolu

    public struct Spot: Equatable, Sendable {
        public let latitude: Double
        public let longitude: Double
    }

    public struct Track: Equatable, Sendable {
        /// Geçtiği yerler, eskiden yeniye.
        public let past: [Spot]
        /// Geçmesi beklenen yerler, şimdiki yerinden başlar.
        public let forecast: [Spot]
        /// Merkezin kalması beklenen alan.
        public let cone: [Spot]

        public var now: Spot? { past.last ?? forecast.first }
    }

    public func track(http: any HTTPFetching) async throws -> Track {
        guard let path else { throw URLError(.badURL) }
        return try Self.readTrack(await http.data(for: HTTPRequest(url: path)))
    }

    static func readTrack(_ data: Data) throws -> Track {
        let features = try JSONDecoder().decode(Shapes.self, from: data).features
        // Parçalar yeniden eskiye numaralıdır: Line_Line_0 yolun son parçasıdır.
        let lines = features.compactMap { shape -> (number: Int, isForecast: Bool, spots: [Spot])? in
            guard let kind = shape.properties.kind, kind.hasPrefix("Line_Line_"), let number = Int(kind.dropFirst(10)),
                case .line(let spots) = shape.geometry
            else { return nil }
            return (number, shape.properties.forecast ?? false, spots)
        }.sorted { $0.number > $1.number }
        func joined(_ parts: [[Spot]]) -> [Spot] {
            parts.joined().reduce(into: []) { if $0.last != $1 { $0.append($1) } }
        }
        var cone: [Spot] = []
        for shape in features where shape.properties.kind == "Poly_Cones" {
            if case .area(let spots) = shape.geometry { cone = spots }
        }
        return Track(
            past: joined(lines.filter { !$0.isForecast }.map(\.spots)), forecast: joined(lines.filter(\.isForecast).map(\.spots)), cone: cone)
    }

    private struct Shapes: Decodable {
        struct Feature: Decodable {
            let properties: Facts
            let geometry: Shape
        }
        struct Facts: Decodable {
            let kind: String?
            let forecast: Bool?
            enum CodingKeys: String, CodingKey { case kind = "Class", forecast }
        }
        let features: [Feature]
    }

    private enum Shape: Decodable {
        case line([Spot]), area([Spot]), other

        private enum CodingKeys: String, CodingKey { case type, coordinates }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func spots(_ pairs: [[Double]]) -> [Spot] {
                pairs.compactMap { $0.count >= 2 ? Spot(latitude: $0[1], longitude: $0[0]) : nil }
            }
            switch try values.decode(String.self, forKey: .type) {
            case "LineString": self = .line(spots(try values.decode([[Double]].self, forKey: .coordinates)))
            case "Polygon": self = .area(spots(try values.decode([[[Double]]].self, forKey: .coordinates).first ?? []))
            default: self = .other
            }
        }
    }
}
