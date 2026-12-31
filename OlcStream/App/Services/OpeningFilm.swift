import StreamCore
import SwiftUI

/// Açılış sahnesindeki televizyonda görünen, hesaplara yeni eklenmiş film. Afişi ve sahneleri önceden inip saklanır, açılışı bekletmez.
struct OpeningFilm {
    struct Scene {
        let picture: Image
        /// Genişliğin yüksekliğe oranı.
        let ratio: Double
    }

    let name: String
    let poster: Image
    let ratio: Double
    /// Filmden durağan kareler. Bulunamadıysa boştur.
    var scenes: [Scene] = []

    private static let nameKey = "acilisFilmi"
    /// Açılışta görünmüş filmler, en son görünen sonda.
    private static let shownKey = "acilisGosterilenFilmler"
    private static let sceneCountKey = "acilisFilmiSahneleri"

    private static func file(_ name: String) -> URL { .cachesDirectory.appending(path: "acilis-\(name).jpg") }

    /// Önceden hazırlanan film. Her film bir kez alınır, sonraki açılışta başkası görünür.
    static func takeNext() -> OpeningFilm? {
        let defaults = UserDefaults.standard
        guard let name = defaults.string(forKey: nameKey), let poster = picture("afis") else { return nil }
        defaults.removeObject(forKey: nameKey)
        let shown = (defaults.stringArray(forKey: shownKey) ?? []).filter { $0 != name } + [name]
        defaults.set(Array(shown.suffix(200)), forKey: shownKey)
        let scenes = (0..<defaults.integer(forKey: sceneCountKey)).compactMap { picture("sahne\($0)") }
        return OpeningFilm(name: name, poster: poster.picture, ratio: poster.ratio, scenes: scenes)
    }

    private static func picture(_ name: String) -> Scene? {
        guard let image = UIImage(contentsOfFile: file(name).path(percentEncoded: false)), image.size.height > 0 else {
            return nil
        }
        return Scene(picture: Image(uiImage: image), ratio: image.size.width / image.size.height)
    }

    /// Sonraki açılış için, henüz görünmemiş en yeni filmi saklar. Hepsi göründüyse en eski görünenden yeniden başlar. Gizli, kilitli ve yetişkin kategorileri katılmaz.
    @MainActor
    static func prepareNext(from model: AppModel) async {
        guard let catalog = model.catalog(of: .movie) else { return }
        let defaults = UserDefaults.standard
        let adult = Set(model.allCategories(of: .movie).filter(\.isAdult).map(\.id))
        let ready = defaults.string(forKey: nameKey)
        let shown = defaults.stringArray(forKey: shownKey) ?? []
        let films = catalog.newest.filter { $0.artworkURL != nil && !adult.contains($0.categoryID) }
        guard !films.isEmpty else {
            defaults.removeObject(forKey: nameKey)
            return
        }
        // Afişi inmeyen film atlanır.
        let unseen = films.filter { !shown.contains($0.name) }
        let seen = films.filter { shown.contains($0.name) }
            .sorted { (shown.firstIndex(of: $0.name) ?? 0) < (shown.firstIndex(of: $1.name) ?? 0) }
        for film in (unseen + seen).prefix(4) {
            if film.name == ready { return }
            guard let poster = await download(model.artworkURL(of: film), width: 320) else { continue }
            var info = await model.info(for: film)
            if info == nil { info = try? await model.titles.film(named: film.name) }
            var scenes: [Data] = []
            if let info {
                for url in await model.titles.scenes(of: info).prefix(3) {
                    if let scene = await download(url, width: 780) { scenes.append(scene) }
                }
            }
            guard !Task.isCancelled else { return }
            // Yarım kalırsa eski ad yeni resimlerle görünmesin.
            defaults.removeObject(forKey: nameKey)
            do {
                try poster.write(to: file("afis"), options: .atomic)
                for (index, scene) in scenes.enumerated() { try scene.write(to: file("sahne\(index)"), options: .atomic) }
            } catch { return }
            defaults.set(scenes.count, forKey: sceneCountKey)
            defaults.set(film.name, forKey: nameKey)
            return
        }
    }

    private static func download(_ url: URL?, width: Double) async -> Data? {
        guard let url, let data = try? await URLSession.shared.data(from: url).0, let image = UIImage(data: data),
            image.size.width > 0,
            let small = await image.byPreparingThumbnail(
                ofSize: CGSize(width: width, height: width * image.size.height / image.size.width))
        else { return nil }
        return small.jpegData(compressionQuality: 0.8)
    }
}
