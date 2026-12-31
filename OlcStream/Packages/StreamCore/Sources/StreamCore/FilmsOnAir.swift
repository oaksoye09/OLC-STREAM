import Foundation

/// Bir kanalda şu an oynayan film.
public struct FilmOnAir: Identifiable, Hashable, Sendable {
    public var id: String { channel.id }
    public let channel: MediaItem
    public let programme: Programme
    /// Filmin görseli ve puanı. Hangi film olduğundan emin olunamazsa boştur.
    public let info: TitleInfo?

    public init(channel: MediaItem, programme: Programme, info: TitleInfo?) {
        self.channel = channel
        self.programme = programme
        self.info = info
    }
}

extension Programme {
    /// Akışı bilinmeyen saatlere sunucuların yazdığı adlar, film adı değildir.
    private static let placeholders: Set<String> = [
        "canliyayin", "canli", "live", "livebroadcast", "yayinakisi", "bilgiyok", "programbilgisiyok", "noinformation", "noinfo", "tba",
    ]

    /// Yayın akışı türü bildirmez. Sinema kanalındaki 70 dakikadan uzun program film sayılır.
    func isFilm(on channel: MediaItem, at date: Date) -> Bool {
        let minutes = end.timeIntervalSince(start) / 60
        // Akışı olmayan kanalda bazı sunucular kanalın kendi adını yazar.
        let key = title.titleKey
        return start <= date && end > date && (70...240).contains(minutes)
            && key != channel.name.titleKey && !Self.placeholders.contains(key)
    }
}

extension [Programme] {
    public func film(on channel: MediaItem, at date: Date = .now) -> Programme? {
        first { $0.isFilm(on: channel, at: date) }
    }
}

extension MediaItem {
    private static let filmStems = ["sinema", "film", "movie", "cine", "yesilcam"]

    /// Adında sinema geçen kanal.
    var isFilmChannel: Bool {
        let words = name.searchKey.split { !($0.isLetter || $0.isNumber) }
        return words.contains { word in Self.filmStems.contains { word.hasPrefix($0) } }
            || zip(words, words.dropFirst()).contains { $0 == "box" && $1 == "office" }
    }
}

extension Catalog {
    /// Adında sinema geçen kanallar. `preferred` (son izlenenler, favoriler) başa gelir, diğer ülkelerinkiler sona.
    public func filmChannels(preferred: [MediaItem] = [], limit: Int = 160) -> [MediaItem] {
        let rank = { (group: LiveGroup) in group == .movies ? 0 : group == .abroad ? 2 : 1 }
        let groups = (0...2).flatMap { place in liveSections.filter { $0.group != .radio && rank($0.group) == place } }
        var names = Set<String>()
        var channels: [MediaItem] = []
        for item in preferred + groups.flatMap(\.sections).flatMap(\.items) where channels.count < limit {
            if item.isFilmChannel, names.insert(item.name.titleKey).inserted { channels.append(item) }
        }
        return channels
    }

    /// Yayın akışı olmadan da film oynattığı bilinen kanallar: oyuncu kanalları, 7/24 kanalları ve adı hesaptaki
    /// bir filmin veya dizinin adı olanlar.
    public func allDayFilmChannels() -> [MediaItem] {
        (liveSections.first { $0.group == .movies }?.channels ?? []).filter { item in
            if OwnFilmChannel.isAllDay(item.name) || LiveGroup.isActorChannel(item.name) { return true }
            return !item.isFilmChannel && item.name.filmKeys.contains(where: filmNames.contains)
        }
    }
}

extension [FilmOnAir] {
    /// Aynı film bir kez görünür. Önce görseli bulunanlar, aralarında puanı yüksek olan başta.
    public var ranked: [FilmOnAir] {
        var films = Set<String>()
        return enumerated()
            .sorted { first, second in
                let (a, b) = (first.element.info, second.element.info)
                if (a == nil) != (b == nil) { return a != nil }
                let (x, y) = (a?.rating ?? 0, b?.rating ?? 0)
                return x == y ? first.offset < second.offset : x > y
            }
            .map(\.element)
            .filter { films.insert($0.info?.id ?? $0.programme.title.titleKey).inserted }
    }
}
