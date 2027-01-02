import StreamCore
import SwiftUI

/// Kartların kendiliğinden geçişinin, ekran kilitlenince sesli sürebileceği bölümler. Her biri ayrı açılır.
enum LockSection: String, CaseIterable, Identifiable {
    case home, live, movie, series, radio, discover

    var id: Self { self }
    var key: String { "kilitteSurer-\(rawValue)" }
    /// Kullanıcı kapatmadıkça açıktır.
    var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    var title: String {
        switch self {
        case .home: tr("Ana sayfa")
        case .live: tr("Canlı")
        case .movie: tr("Film")
        case .series: tr("Dizi")
        case .radio: tr("Radyo")
        case .discover: tr("Keşfet (kanallar)")
        }
    }
}

/// Kilit ekranında sırası gelince çalınacak kanal, film, dizi veya radyo.
struct LockTrack {
    let id: String
    /// Filmin jeneriği yerine içinden bir yer çalınır.
    var startsInside = false
    /// Kameraların sesi açılmaz.
    var isSilent = false
    /// Küçük pencerede beğenilince sayfası açılacak içerik.
    var item: MediaItem?
    /// Adres ancak sırası gelince istenir.
    let station: @MainActor () async -> RadioStation?

    @MainActor
    init(_ station: RadioStation, isSilent: Bool = false) {
        id = station.id
        self.isSilent = isSilent
        self.station = { station }
    }

    @MainActor
    init(_ item: MediaItem, model: AppModel) {
        id = item.id
        self.item = item
        startsInside = item.kind != .live
        station = {
            guard let url = await Self.address(of: item, model: model) else { return nil }
            return RadioStation(item, url: url, category: "")
        }
    }

    @MainActor
    private static func address(of item: MediaItem, model: AppModel) async -> URL? {
        switch item.kind {
        case .live:
            if item.addonID != nil { return try? await model.resolvedLiveURL(for: item) }
            if let url = model.liveURL(for: item) { return url }
            return try? await model.resolvedLiveURL(for: item)
        case .movie: return try? await model.streams(for: .movie(item)).first?.url
        case .series:
            guard let episode = await FirstEpisodes.episode(of: item, model: model) else { return nil }
            return try? await model.streams(for: .episode(episode, series: item)).first?.url
        }
    }
}

/// Bir kart sırasının kilit ekranındaki karşılığı.
struct LockTour {
    let section: LockSection
    /// Geçiş süresi başka bölümünse: kameralar Keşfet'in kilit ayarını, kendi süresini kullanır.
    var cards: CardSection?
    /// Kartların sesi kapalıyken kilitte de ses başlamaz.
    let isAudible: Bool
    let tracks: @MainActor () -> [LockTrack]

    var durationSection: CardSection { cards ?? CardSection(section) }
}

/// Bölümün aç kapa anahtarı.
struct LockToggle: View {
    private let title: String
    @AppStorage private var isOn: Bool

    init(_ title: String, section: LockSection) {
        self.title = title
        _isOn = AppStorage(wrappedValue: true, section.key)
    }

    var body: some View { Toggle(title, isOn: $isOn) }
}
