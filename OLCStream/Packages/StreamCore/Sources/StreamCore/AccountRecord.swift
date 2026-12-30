import Foundation

/// Bir hesabın kanallarının izlenirken ölçülen hızı, görüntüsü ve sorunları.
public struct AccountRecord: Codable, Equatable, Sendable {
    /// Bundan az kanal açıldıysa hesap için yargıya varılmaz.
    public static let enough = 3
    private static let limit = 200

    /// Açılan kanal sayısı.
    public private(set) var opened = 0
    /// Oynarken takılma sayısı.
    public private(set) var stalls = 0
    /// Hiç açılmayan yayın sayısı.
    public private(set) var failures = 0
    /// Kanalın ortalama kaç saniyede açıldığı.
    public private(set) var seconds: Double?
    /// Görüntü yükseklikleri ve kaç kez görüldükleri.
    private var heights: [Int: Int] = [:]

    public init() {}

    public var isMeasured: Bool { opened + failures >= Self.enough }

    /// En sık görülen görüntü: "4K", "Full HD", "HD", "SD".
    public var picture: String? {
        // Eşitlikte daha iyi görüntü yazılır.
        heights.max { ($0.value, $0.key) < ($1.value, $1.key) }.map { Self.name(ofHeight: $0.key) }
    }

    private static func name(ofHeight height: Int) -> String {
        switch height {
        case 1440...: "4K"
        case 1000...: "Full HD"
        case 700...: "HD"
        default: "SD"
        }
    }

    private var pictureRank: Int {
        switch picture {
        case "4K": 0
        case "Full HD": 1
        case "HD": 2
        case nil: 3
        default: 4
        }
    }

    /// Kanal başına düşen sorun. Hiç açılmamak takılmaktan ağırdır.
    private var trouble: Double {
        let tries = opened + failures
        return tries == 0 ? 0 : Double(stalls + 3 * failures) / Double(tries)
    }

    /// Önce sorunsuzluk, sonra açılış hızı, sonra görüntü. Küçük farklar sırayı değiştirmesin diye basamaklıdır.
    private var rank: [Int] {
        [isMeasured ? 0 : 1, Int((min(trouble, 10) * 4).rounded()), Int(min(seconds ?? 60, 60).rounded()), pictureRank]
    }

    /// En iyi hesap başta. Eşitlikte verilen sıra korunur.
    public static func ranked<ID>(_ records: [(id: ID, record: AccountRecord)]) -> [(id: ID, record: AccountRecord)] {
        records.enumerated()
            .sorted { ($0.element.record.rank + [$0.offset]).lexicographicallyPrecedes($1.element.record.rank + [$1.offset]) }
            .map(\.element)
    }

    mutating func noteOpening(after duration: Double) {
        opened += 1
        seconds = seconds.map { $0 * 0.7 + duration * 0.3 } ?? duration
        fade()
    }

    mutating func noteStall() { stalls += 1 }

    mutating func noteFailure() {
        failures += 1
        fade()
    }

    mutating func note(height: Int) {
        guard height > 0 else { return }
        heights[height, default: 0] += 1
    }

    /// Eski ölçümler zamanla hafifler, düzelen hesap öne geçebilir.
    private mutating func fade() {
        guard opened + failures > Self.limit else { return }
        opened /= 2
        stalls /= 2
        failures /= 2
        heights = heights.mapValues { $0 / 2 }.filter { $0.value > 0 }
    }
}
