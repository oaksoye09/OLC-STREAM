import Foundation

/// Film ve bölümlerin nerede kaldığı.
public struct WatchProgress: Codable, Equatable, Sendable {
    public struct EpisodeMark: Codable, Hashable, Sendable {
        public let season: Int
        public let number: Int

        public init(season: Int, number: Int) {
            self.season = season
            self.number = number
        }
    }

    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public var id: String { WatchProgress.key(item, episode) }
        public let item: MediaItem
        public let episode: EpisodeMark?
        public let position: Double
        public let length: Double
        public let isFinished: Bool
        /// Biten bölümün ardından izlenecek bölüm.
        public let next: EpisodeMark?
        public let date: Date

        public var fraction: Double { length > 0 ? min(position / length, 1) : 0 }
    }

    private static let limit = 1000
    private var entries: [String: Entry] = [:]
    /// "İzlemeye devam et" sırasından elle çıkarılanlar.
    private var dismissed: Set<String> = []

    public init() {}

    /// Yazılar akarken kapatılan film de bitmiş sayılır.
    public mutating func note(
        _ item: MediaItem, episode: EpisodeMark? = nil, position: Double, length: Double, next: EpisodeMark? = nil,
        at date: Date = .now
    ) {
        guard length > 0, position >= 0 else { return }
        let entry = Entry(
            item: item, episode: episode, position: position, length: length,
            isFinished: position / length >= 0.93, next: next, date: date)
        // Kazayla açılıp hemen kapatılan içerik listeye girmez, izlenmiş olan da başa dönmez.
        guard entry.isFinished || position >= 30 else { return }
        entries[entry.id] = entry
        dismissed.remove(item.id)
        if entries.count > Self.limit, let oldest = entries.values.min(by: { $0.date < $1.date }) {
            entries[oldest.id] = nil
        }
    }

    public mutating func setWatched(
        _ isWatched: Bool, _ item: MediaItem, episode: EpisodeMark? = nil, next: EpisodeMark? = nil, at date: Date = .now
    ) {
        let key = Self.key(item, episode)
        entries[key] = isWatched
            ? Entry(item: item, episode: episode, position: 1, length: 1, isFinished: true, next: next, date: date) : nil
    }

    /// Devam edilecek saniye. Baştan başlanacaksa `nil`.
    public func resumePoint(_ item: MediaItem, episode: EpisodeMark? = nil) -> Double? {
        guard let entry = entries[Self.key(item, episode)], !entry.isFinished else { return nil }
        // Hatırlamak için birkaç saniye geriden başlar.
        return max(entry.position - 5, 0)
    }

    public func isWatched(_ item: MediaItem, episode: EpisodeMark? = nil) -> Bool {
        entries[Self.key(item, episode)]?.isFinished ?? false
    }

    public func fraction(_ item: MediaItem, episode: EpisodeMark? = nil) -> Double? {
        entries[Self.key(item, episode)].flatMap { $0.isFinished ? nil : $0.fraction }
    }

    /// Dizinin en son izlenen bölümü.
    public func latest(of item: MediaItem) -> Entry? {
        entries.values.filter { $0.item.id == item.id }.max { $0.date < $1.date }
    }

    /// Yarım kalan filmler ve sıradaki bölümü olan diziler, en son izlenen başta. Her içerik bir kez geçer.
    public var continueWatching: [Entry] {
        Dictionary(grouping: entries.values, by: \.item.id).values
            .compactMap { $0.max { $0.date < $1.date } }
            .filter { (!$0.isFinished || $0.next != nil) && !dismissed.contains($0.item.id) }
            .sorted { $0.date > $1.date }
    }

    /// Bitmiş filmler ve en az bir bölümü bitmiş diziler, en son izlenen başta.
    public var watched: [MediaItem] {
        Dictionary(grouping: entries.values.filter(\.isFinished), by: \.item.id).values
            .compactMap { $0.max { $0.date < $1.date } }
            .sorted { $0.date > $1.date }
            .map(\.item)
    }

    /// Son izlenen filmler ya da diziler, bitenler de içinde. Sıradan elle çıkarılanlar görünmez.
    public func recent(_ kind: MediaKind) -> [MediaItem] {
        Dictionary(grouping: entries.values.filter { $0.item.kind == kind }, by: \.item.id).values
            .compactMap { $0.max { $0.date < $1.date } }
            .filter { !dismissed.contains($0.item.id) }
            .sorted { $0.date > $1.date }
            .map(\.item)
    }

    public mutating func dismiss(_ item: MediaItem) {
        dismissed.insert(item.id)
    }

    /// Son izlenmesinin üstünden bu kadar saat geçen film veya dizileri unutur. Dizinin bir bölümü yeni
    /// izlendiyse eski bölümlerinin işaretleri de kalır.
    public mutating func removeAll(_ kind: MediaKind, olderThan hours: Int, now: Date = .now) {
        guard hours != RecentChannels.off else { return }
        let old = Dictionary(grouping: entries.values.filter { $0.item.kind == kind }, by: \.item.id)
            .filter { _, seen in seen.allSatisfy { now.timeIntervalSince($0.date) >= Double(hours) * 3600 } }
        guard !old.isEmpty else { return }
        entries = entries.filter { old[$0.value.item.id] == nil }
    }

    public mutating func removeAll(from sourceID: UUID) {
        entries = entries.filter { $0.value.item.sourceID != sourceID }
    }

    /// Yedekten gelenleri ekler, aynı içerikte yeni olan kalır.
    public mutating func merge(_ other: WatchProgress) {
        entries.merge(other.entries) { $0.date >= $1.date ? $0 : $1 }
    }

    private static func key(_ item: MediaItem, _ episode: EpisodeMark?) -> String {
        episode.map { "\(item.id)#\($0.season)x\($0.number)" } ?? item.id
    }
}
