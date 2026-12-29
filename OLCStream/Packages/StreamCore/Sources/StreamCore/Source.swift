import Foundation

/// Kullanıcının eklediği bir hesap veya liste. Gizli bilgi içermez.
public struct Source: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case xtream
        case playlistURL
        case playlistFile
        case plex
        case addon
        case stalker
        /// Kullanıcının kendi Jellyfin veya Emby sunucusu.
        case mediaServer
        /// Kullanıcının eklediği film/dizi sitesi. Sayfaları uygulama kendisi okur.
        case site
    }

    public let id: UUID
    public var name: String
    public let kind: Kind

    public init(id: UUID = UUID(), name: String, kind: Kind) {
        self.id = id
        self.name = name
        self.kind = kind
    }

    public var mediaKinds: [MediaKind] {
        switch kind {
        case .xtream, .addon, .stalker: MediaKind.allCases
        case .plex, .mediaServer, .site: [.movie, .series]
        case .playlistURL, .playlistFile: [.live]
        }
    }
}

/// Keychain'de saklanan bilgi.
public enum SourceSecret: Hashable, Codable, Sendable {
    case xtream(XtreamAccount)
    case playlist(URL)
    case plex(PlexAccess)
    /// Eklentinin adresi. Bazı eklentiler ayarları ve anahtarları adresin içinde taşır.
    case addon(URL)
    case stalker(StalkerAccount)
    case mediaServer(MediaServerAccess)
    case site(URL)
}

/// iPhone'un yerleşik oynatıcısının açamadığı, doğrudan gömülü oynatıcıyla açılan dosya türleri.
public enum PlaybackSupport {
    private static let unsupported: Set<String> = ["mkv", "avi", "wmv", "flv", "ts", "mpg", "mpeg", "webm", "rmvb"]

    public static func needsEmbeddedPlayer(_ url: URL) -> Bool {
        if unsupported.contains(url.pathExtension.lowercased()) { return true }
        // Stalker portalları dosya türünü "live.php?extension=ts" biçiminde yazar.
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        return query?.contains { $0.name == "extension" && unsupported.contains($0.value?.lowercased() ?? "") } ?? false
    }
}
