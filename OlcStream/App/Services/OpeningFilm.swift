import StreamCore
import SwiftUI

/// Açılış sahnesindeki televizyonda görünen, hesaplara yeni eklenmiş film. Afişi önceden inip saklanır, açılışı bekletmez.
struct OpeningFilm {
    let name: String
    let poster: Image
    /// Afişin genişliğinin yüksekliğine oranı.
    let ratio: Double

    private static let nameKey = "acilisFilmi"
    private static let file = URL.cachesDirectory.appending(path: "acilis-afisi.jpg")

    /// Önceki açılışta saklanan film.
    static func saved() -> OpeningFilm? {
        guard let name = UserDefaults.standard.string(forKey: nameKey),
            let image = UIImage(contentsOfFile: file.path(percentEncoded: false)), image.size.height > 0
        else { return nil }
        return OpeningFilm(name: name, poster: Image(uiImage: image), ratio: image.size.width / image.size.height)
    }

    /// Sonraki açılış için yeni eklenen filmlerden birini saklar. Gizli, kilitli ve yetişkin kategorileri katılmaz.
    @MainActor
    static func prepareNext(from model: AppModel) async {
        guard let catalog = model.catalog(of: .movie) else { return }
        let adult = Set(model.allCategories(of: .movie).filter(\.isAdult).map(\.id))
        let last = UserDefaults.standard.string(forKey: nameKey)
        let films = catalog.newest
            .filter { $0.artworkURL != nil && !adult.contains($0.categoryID) }
            .prefix(12)
        guard !films.isEmpty else {
            UserDefaults.standard.removeObject(forKey: nameKey)
            try? FileManager.default.removeItem(at: file)
            return
        }
        // Afişi inmeyen film atlanır.
        for film in films.filter({ $0.name != last }).shuffled().prefix(3) {
            guard let url = model.artworkURL(of: film),
                let data = try? await URLSession.shared.data(from: url).0,
                let image = UIImage(data: data), image.size.width > 0,
                let small = await image.byPreparingThumbnail(
                    ofSize: CGSize(width: 320, height: 320 * image.size.height / image.size.width)),
                let jpeg = small.jpegData(compressionQuality: 0.85)
            else { continue }
            guard !Task.isCancelled, (try? jpeg.write(to: file, options: .atomic)) != nil else { return }
            UserDefaults.standard.set(film.name, forKey: nameKey)
            return
        }
    }
}
