import Foundation

/// Son iki saatin yağış radarı, RainViewer'dan. Kişisel kullanım için ücretsizdir, haritada kaynağı yazılır.
public struct WeatherRadar: Equatable, Sendable {
    public struct Frame: Equatable, Sendable, Identifiable {
        public var id: String { base }
        public let date: Date
        /// Karelerin ortak adresi, sonuna büyütme ve yer eklenir.
        let base: String

        public func url(_ tile: Tile) -> URL? {
            // 2 renk düzeni, 1_1 yumuşatma ve karın ayrı rengi.
            URL(string: "\(base)/512/\(tile.z)/\(tile.x)/\(tile.y)/2/1_1.png")
        }
    }

    /// Haritanın bir karesi.
    public struct Tile: Equatable, Sendable {
        public let z, x, y: Int

        public init(z: Int, x: Int, y: Int) { (self.z, self.x, self.y) = (z, x, y) }

        /// Radar bundan yakını vermez, daha yakında üst karenin bir parçası büyütülür.
        public static let deepest = 7

        /// Gerçekten indirilecek kare ve bu karenin onun içindeki yeri (sıfır ile bir arası).
        public var source: (tile: Tile, x: Double, y: Double, size: Double) {
            guard z > Self.deepest else { return (self, 0, 0, 1) }
            let parts = 1 << (z - Self.deepest)
            let size = 1 / Double(parts)
            return (Tile(z: Self.deepest, x: x / parts, y: y / parts), Double(x % parts) * size, Double(y % parts) * size, size)
        }
    }

    /// Eskiden yeniye.
    public let frames: [Frame]

    public static func load(http: any HTTPFetching) async throws -> WeatherRadar {
        let url = URL(string: "https://api.rainviewer.com/public/weather-maps.json")!
        return try WeatherRadar(data: await http.data(for: HTTPRequest(url: url)))
    }

    init(data: Data) throws {
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard answer.host.hasPrefix("https://") else { throw SourceError.unexpectedResponse }
        frames = answer.radar.past.sorted { $0.time < $1.time }.map {
            Frame(date: Date(timeIntervalSince1970: $0.time), base: answer.host + $0.path)
        }
    }

    private struct Answer: Decodable {
        struct Radar: Decodable { let past: [Image] }
        struct Image: Decodable {
            let time: Double
            let path: String
        }
        let host: String
        let radar: Radar
    }
}
