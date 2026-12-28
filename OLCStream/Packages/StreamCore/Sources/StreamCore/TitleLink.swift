import Foundation

/// Widget'tan uygulamadaki film veya dizi sayfasına giden adres: "olcplayer://yapim/movie/tt0133093".
public struct TitleLink: Equatable, Sendable {
    public let id: String
    public let kind: MediaKind

    public init(id: String, kind: MediaKind) {
        self.id = id
        self.kind = kind
    }

    /// Adresi başka uygulamalar da açabildiği için yalnızca IMDb kimliği kabul edilir.
    public init?(url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        guard url.scheme == "olcplayer", url.host() == "yapim", parts.count == 2,
            let kind = MediaKind(rawValue: parts[0]), kind != .live,
            parts[1].wholeMatch(of: /tt[0-9]{5,12}/) != nil
        else { return nil }
        self.init(id: parts[1], kind: kind)
    }

    public var url: URL? {
        URL(string: "olcplayer://yapim/\(kind.rawValue)/\(id)")
    }
}
