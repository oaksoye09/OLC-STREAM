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
    /// Afiş ve sahnelerin diskteki halleri, aynı sırayla.
    private var files: [UIImage] = []

    init(name: String, poster: Image, ratio: Double, scenes: [Scene] = []) {
        self.name = name
        self.poster = poster
        self.ratio = ratio
        self.scenes = scenes
    }

    /// Resimleri arkada açılmış hali. Açılmamış resim ilk çizildiği karede sahneyi durdurur.
    func prepared() async -> OpeningFilm {
        var opened: [UIImage] = []
        for file in files { opened.append(await file.byPreparingForDisplay() ?? file) }
        guard let first = opened.first, opened.count == scenes.count + 1 else { return self }
        let pictures = zip(opened.dropFirst(), scenes).map { Scene(picture: Image(uiImage: $0), ratio: $1.ratio) }
        return OpeningFilm(name: name, poster: Image(uiImage: first), ratio: ratio, scenes: pictures)
    }

    /// Resimleri inmiş, açılışta gösterilmeye hazır film.
    private struct Ready: Codable {
        let name: String
        /// Resimlerin durduğu klasör.
        let folder: String
        let sceneCount: Int
        var isShown = false

        var url: URL { OpeningFilm.home.appending(path: folder) }
        var poster: URL { url.appending(path: "afis.jpg") }
        func scene(_ index: Int) -> URL { url.appending(path: "sahne\(index).jpg") }
    }

    private static let readyKey = "acilisHazirFilmler"
    /// Açılışta görünmüş filmler, en son görünen sonda.
    private static let shownKey = "acilisGosterilenFilmler"
    /// Uygulama art arda açılıp kapatılsa da her açılışta başka film çıksın diye önden hazırlananlar.
    private static let readyCount = 6

    private static var home: URL { .cachesDirectory.appending(path: "acilis-filmleri") }

    private static var ready: [Ready] {
        get {
            UserDefaults.standard.data(forKey: readyKey).flatMap { try? JSONDecoder().decode([Ready].self, from: $0) } ?? []
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: readyKey) }
    }

    /// Sıradaki film. Yenisi hazırlanamadıysa en eski görünen yeniden gelir.
    static func takeNext() -> OpeningFilm? {
        // Sistem yer açmak için resimleri silmiş olabilir.
        var films = ready.filter { FileManager.default.fileExists(atPath: $0.poster.path(percentEncoded: false)) }
        guard let index = films.firstIndex(where: { !$0.isShown }) ?? films.indices.first,
            let poster = picture(films[index].poster) else { return nil }
        var film = films.remove(at: index)
        film.isShown = true
        ready = films + [film]
        let defaults = UserDefaults.standard
        let shown = (defaults.stringArray(forKey: shownKey) ?? []).filter { $0 != film.name } + [film.name]
        defaults.set(Array(shown.suffix(200)), forKey: shownKey)
        let scenes = (0..<film.sceneCount).compactMap { picture(film.scene($0)) }
        var next = OpeningFilm(name: film.name, poster: poster.scene.picture, ratio: poster.scene.ratio, scenes: scenes.map(\.scene))
        next.files = [poster.file] + scenes.map(\.file)
        return next
    }

    private struct Picture {
        let scene: Scene
        let file: UIImage
    }

    private static func picture(_ file: URL) -> Picture? {
        guard let image = UIImage(contentsOfFile: file.path(percentEncoded: false)), image.size.height > 0 else {
            return nil
        }
        return Picture(scene: Scene(picture: Image(uiImage: image), ratio: image.size.width / image.size.height), file: image)
    }

    /// Sonraki açılışlar için, henüz görünmemiş en yeni filmleri saklar. Hepsi göründüyse en eski görünenden yeniden başlar. Gizli, kilitli ve yetişkin kategorileri katılmaz.
    @MainActor
    static func prepareNext(from model: AppModel) async {
        guard let catalog = model.catalog(of: .movie) else { return }
        let adult = Set(model.allCategories(of: .movie).filter(\.isAdult).map(\.id))
        let shown = UserDefaults.standard.stringArray(forKey: shownKey) ?? []
        let films = catalog.newest.filter { $0.artworkURL != nil && !adult.contains($0.categoryID) }
        let names = Set(films.map(\.name))
        // Bu arada gizlenen ya da listeden kalkan film de çıkarılır.
        ready = ready.filter { names.contains($0.name) }
        let unseen = films.filter { !shown.contains($0.name) }
        let seen = films.filter { shown.contains($0.name) }
            .sorted { (shown.firstIndex(of: $0.name) ?? 0) < (shown.firstIndex(of: $1.name) ?? 0) }
        var next: [Ready] = []
        // Afişi inmeyen film atlanır.
        for film in (unseen + seen).prefix(readyCount * 2) where next.count < readyCount {
            if let known = ready.first(where: { $0.name == film.name }) {
                // Yeni film gelmediyse ekranda duran film hemen yeniden sıraya girmez.
                if !known.isShown { next.append(known) }
                continue
            }
            guard let new = await download(film, from: model) else { continue }
            guard !Task.isCancelled else { return }
            next.append(new)
            // Uygulama yarıda kapatılırsa inenler kaybolmaz.
            ready = arranged(next)
        }
        ready = arranged(next)
        let kept = Set(ready.map(\.folder))
        for folder in (try? FileManager.default.contentsOfDirectory(atPath: home.path(percentEncoded: false))) ?? []
        where !kept.contains(folder) {
            try? FileManager.default.removeItem(at: home.appending(path: folder))
        }
    }

    /// Önce sıradakiler, sonra henüz bakılmayan hazırlar, en sonda görünenlerin yenileri.
    private static func arranged(_ next: [Ready]) -> [Ready] {
        let names = Set(next.map(\.name))
        let others = ready.filter { !names.contains($0.name) }
        return next + others.filter { !$0.isShown }.prefix(max(0, readyCount - next.count)) + others.filter(\.isShown).suffix(readyCount)
    }

    @MainActor
    private static func download(_ film: MediaItem, from model: AppModel) async -> Ready? {
        guard let poster = await download(model.artworkURL(of: film), width: 320) else { return nil }
        var info = await model.info(for: film)
        if info == nil { info = try? await model.titles.film(named: film.name) }
        var scenes: [Data] = []
        if let info {
            for url in await model.titles.scenes(of: info).prefix(3) {
                if let scene = await download(url, width: 780) { scenes.append(scene) }
            }
        }
        let new = Ready(name: film.name, folder: UUID().uuidString, sceneCount: scenes.count)
        do {
            try FileManager.default.createDirectory(at: new.url, withIntermediateDirectories: true)
            try poster.write(to: new.poster, options: .atomic)
            for (index, scene) in scenes.enumerated() { try scene.write(to: new.scene(index), options: .atomic) }
        } catch { return nil }
        return new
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
