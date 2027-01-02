import Foundation
import Observation
import StreamCore

/// Açık olan film veya bölümün OpenSubtitles altyazıları.
@MainActor
@Observable
final class OnlineSubtitles {
    enum State: Equatable {
        case idle
        case loading
        case ready
        /// Altyazı bulunamadı veya indirilemedi, nedeni kullanıcıya gösterilir.
        case unavailable(String)
    }

    private(set) var state = State.idle
    private(set) var options: [SubtitleOption] = []
    private(set) var selected: SubtitleOption?
    private(set) var subtitle: Subtitle?
    /// Kullanıcının kendi dosyasının adı.
    private(set) var ownFile: String?
    /// Artı değer yazıyı geciktirir.
    var delay = 0.0

    @ObservationIgnored private let directory = SubtitleDirectory(http: URLSessionFetcher())
    /// Sonraki bölümde de altyazı aynı dilde açılsın diye.
    @ObservationIgnored private var language = SubtitleStyle.automaticLanguage
    /// Geç gelen yanıt, sonradan yapılan seçimin üzerine yazmasın diye.
    @ObservationIgnored private var request = 0

    func find(imdbID: String?, episode: WatchProgress.EpisodeMark?) async {
        guard let imdbID, imdbID.hasPrefix("tt") else {
            state = .unavailable(tr("Bu içeriğin hangi film veya dizi olduğu bulunamadı."))
            return
        }
        state = .loading
        do {
            let found = try await directory.options(imdbID: imdbID, episode: episode)
            guard !Task.isCancelled else { return }
            options = found
            state = found.isEmpty ? .unavailable(tr("Altyazı bulunamadı.")) : .ready
        } catch {
            guard !Task.isCancelled else { return }
            state = .unavailable(error.userMessage)
            return
        }
        if let language, let first = options.first(where: { $0.language == language }) { await select(first) }
    }

    func select(_ option: SubtitleOption?) async {
        request += 1
        let current = request
        selected = option
        subtitle = nil
        ownFile = nil
        delay = 0
        language = option?.language
        guard let option else { return }
        do {
            let loaded = try await directory.subtitle(option)
            if current == request { subtitle = loaded }
        } catch {
            guard current == request else { return }
            selected = nil
            state = .unavailable(tr("Altyazı indirilemedi. Başka birini dene."))
        }
    }

    /// Kullanıcının Dosyalar'dan seçtiği SRT veya VTT altyazısı. Okunamazsa `false` döner.
    func load(_ file: URL) -> Bool {
        let hasAccess = file.startAccessingSecurityScopedResource()
        defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: file), let own = Subtitle(file: data) else { return false }
        request += 1
        selected = nil
        delay = 0
        subtitle = own
        ownFile = file.lastPathComponent
        return true
    }

    /// Yeni içerik açılınca eskisinin yazıları kalkar, dil seçimi kalır.
    func reset() {
        request += 1
        options = []
        selected = nil
        subtitle = nil
        ownFile = nil
        delay = 0
        state = .idle
    }
}

extension SubtitleOption {
    static func languageName(_ code: String) -> String {
        switch code {
        case "pob": return tr("Portekizce (Brezilya)")
        case "zht": return tr("Çince (geleneksel)")
        default:
            let turkish = AppLanguage.locale
            guard let name = turkish.localizedString(forLanguageCode: code), name != code else { return code.uppercased() }
            return name.prefix(1).uppercased(with: turkish) + name.dropFirst()
        }
    }
}
