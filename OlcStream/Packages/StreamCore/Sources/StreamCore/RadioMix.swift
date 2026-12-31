/// Dünya radyolarını Türler ve Ülkeler kartlarına paylaştırır. Bir radyo yalnızca birinde yer alır.
public struct RadioMix: Sendable {
    /// Sırayla her türden bir radyo.
    public let genres: [RadioStation]
    /// Sırayla her ülkeden bir radyo, önce Türkiye.
    public let countries: [RadioStation]

    public init(_ stations: [RadioStation]) {
        var byGenre: [RadioGenre: [RadioStation]] = [:]
        var byCountry: [[RadioStation]] = []
        let codes = Dictionary(grouping: stations.indices, by: { stations[$0].country })
        let ordered = codes.sorted { first, second in
            if (first.key == "TR") != (second.key == "TR") { return first.key == "TR" }
            return first.value[0] < second.value[0]
        }
        for (_, indices) in ordered {
            var own: [RadioStation] = []
            var given = 0
            for station in indices.map({ stations[$0] }) {
                // Ülkenin en çok dinleneni Ülkeler'de kalır, sonrası sırayla bölünür.
                let genres = station.genres
                if given < own.count, let genre = RadioGenre.general.filter(genres.contains).min(by: {
                    byGenre[$0, default: []].count < byGenre[$1, default: []].count
                }) {
                    byGenre[genre, default: []].append(station)
                    given += 1
                } else {
                    own.append(station)
                }
            }
            byCountry.append(own)
        }
        genres = Self.interleaved(RadioGenre.general.compactMap { byGenre[$0] })
        countries = Self.interleaved(byCountry)
    }

    private static func interleaved(_ lists: [[RadioStation]]) -> [RadioStation] {
        (0..<(lists.map(\.count).max() ?? 0)).flatMap { index in
            lists.compactMap { index < $0.count ? $0[index] : nil }
        }
    }
}
