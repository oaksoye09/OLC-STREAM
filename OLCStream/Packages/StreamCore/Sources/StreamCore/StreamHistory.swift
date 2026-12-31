import Foundation

/// Aynı kanalın hangi hesapta sorunsuz oynadığını hatırlar ve en iyisini öne alır.
public struct StreamHistory: Codable, Equatable, Sendable {
    private struct Trouble: Codable, Equatable {
        var points: Int
        var date: Date
    }

    /// Eski sorunlar unutulur, düzelen yayın yeniden denenir.
    private static let memory: TimeInterval = 24 * 60 * 60
    private static let limit = 9

    private var troubles: [String: Trouble] = [:]
    /// Yayının açılması kaç saniye sürdü. Son ölçümler ağır basar.
    private var openings: [String: Double] = [:]
    /// Hesabın kanalları ortalama kaç saniyede açılıyor. İlk kez açılan kanalda da hızlı hesap böyle bilinir.
    /// Eski kayıtlarda bulunmaz.
    private var accounts: [String: Double]?
    /// Yayınların ölçülen görüntü yüksekliği. Kalitesi adında yazmayan veya yanlış yazan yayın böyle bilinir.
    /// Eski kayıtlarda bulunmaz.
    private var heights: [String: Int]?
    /// Hesapların karşılaştırma sayfasında görünen ölçümleri. Eski kayıtlarda bulunmaz.
    private var records: [String: AccountRecord]?
    /// Kullanıcının elle seçtiği yayınlar.
    private var chosen: Set<String> = []

    public init() {}

    public mutating func stalled(_ item: MediaItem, at date: Date = .now) {
        add(1, to: item, at: date)
        note(item) { $0.noteStall() }
    }

    public mutating func failed(_ item: MediaItem, at date: Date = .now) {
        add(3, to: item, at: date)
        note(item) { $0.noteFailure() }
    }

    /// Açıldı ama "yayın yok" ekranı verdi. Hesabın hatası sayılmaz, bu kanalda sona kalır.
    public mutating func wentOffAir(_ item: MediaItem, at date: Date = .now) { add(3, to: item, at: date) }

    /// Uzun süre takılmadan oynadı.
    public mutating func playedWell(_ item: MediaItem, at date: Date = .now) { add(-3, to: item, at: date) }

    /// Kanal seçildikten görüntü gelene kadar geçen süre.
    public mutating func opened(_ item: MediaItem, after seconds: Double) {
        openings[item.id] = openings[item.id].map { ($0 + seconds) / 2 } ?? seconds
        note(item) { $0.noteOpening(after: seconds) }
        guard let account = item.sourceID?.uuidString else { return }
        let usual = accounts?[account]
        accounts = (accounts ?? [:]).merging([account: usual.map { $0 * 0.7 + seconds * 0.3 } ?? seconds]) { $1 }
    }

    /// Oynayan yayının görüntü yüksekliği.
    public mutating func showed(_ item: MediaItem, height: Int) {
        note(item) { $0.note(height: height) }
        if height > 0 { heights = (heights ?? [:]).merging([item.id: height]) { $1 } }
    }

    public func record(of account: UUID) -> AccountRecord { records?[account.uuidString] ?? AccountRecord() }

    public mutating func clearRecords() { records = nil }

    private mutating func note(_ item: MediaItem, _ change: (inout AccountRecord) -> Void) {
        guard let account = item.sourceID?.uuidString else { return }
        var all = records ?? [:]
        change(&all[account, default: AccountRecord()])
        records = all
    }

    /// `item` verilmezse kanal yeniden otomatik seçime döner.
    public mutating func choose(_ item: MediaItem?, among variants: [MediaItem]) {
        chosen.subtract(variants.map(\.id))
        if let item { chosen.insert(item.id) }
    }

    public func chosen(among variants: [MediaItem]) -> MediaItem? {
        variants.first { chosen.contains($0.id) }
    }

    /// Önce kullanıcının seçtiği, sonra en az sorun çıkaran, sonra hızlı açılan, eşitlikte görüntüsü daha iyi olan.
    public func ranked(_ variants: [MediaItem], at date: Date = .now) -> [MediaItem] {
        variants.enumerated()
            .map { (rank: [chosen.contains($1.id) ? 0 : 1, points(of: $1, at: date), slowness(of: $1), quality(of: $1).rank, $0], item: $1) }
            .sorted { $0.rank.lexicographicallyPrecedes($1.rank) }
            .map(\.item)
    }

    private func quality(of item: MediaItem) -> StreamQuality? {
        switch heights?[item.id] {
        case nil: item.quality
        case .some(..<650): .standard
        case .some(..<1000): .hd
        case .some(..<1400): .fullHD
        default: .ultraHD
        }
    }

    private func opening(of item: MediaItem) -> Double? {
        openings[item.id] ?? item.sourceID.flatMap { accounts?[$0.uuidString] }
    }

    /// Kendisi ya da hesabı çabuk ve sorunsuz açılan yayın varken diğerlerini yoklamak gerekmez.
    public func isKnownFast(_ item: MediaItem, at date: Date = .now) -> Bool {
        opening(of: item) != nil && slowness(of: item) <= 1 && points(of: item, at: date) == 0
    }

    /// Küçük farklar görüntü kalitesinin önüne geçmesin diye süreler basamaklıdır.
    /// Hiç denenmemiş yayın, yavaş olduğu bilinenden önce denenir.
    private func slowness(of item: MediaItem) -> Int {
        guard let seconds = opening(of: item) else { return 1 }
        return switch seconds {
        case ..<2: 0
        case ..<4: 1
        case ..<7.0: 2
        default: 3
        }
    }

    private func points(of item: MediaItem, at date: Date) -> Int {
        guard let trouble = troubles[item.id], date.timeIntervalSince(trouble.date) < Self.memory else { return 0 }
        return trouble.points
    }

    private mutating func add(_ points: Int, to item: MediaItem, at date: Date) {
        troubles = troubles.filter { date.timeIntervalSince($0.value.date) < Self.memory }
        let total = min(self.points(of: item, at: date) + points, Self.limit)
        troubles[item.id] = total > 0 ? Trouble(points: total, date: date) : nil
    }
}

extension StreamQuality? {
    /// 4K öne alınmaz: çok internet ister ve daha kolay takılır.
    fileprivate var rank: Int {
        switch self {
        case .fullHD: 0
        case .hd: 1
        case nil: 2
        case .ultraHD: 3
        case .standard: 4
        }
    }
}
