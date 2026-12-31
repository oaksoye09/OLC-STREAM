import Foundation

/// Sağlayıcının verdiği Stalker portalı ve ona tanımlı MAC adresi.
public struct StalkerAccount: Codable, Hashable, Sendable {
    /// Sonunda `/` olmayan adres, örneğin `http://ornek.test:8080/c`.
    public let portal: URL
    public let mac: String

    /// `http://` veya `https://` yazılmamışsa güvenli bağlantı varsayılır.
    public init(portal address: String, mac: String) throws(SourceError) {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: address.contains("://") ? address : "https://\(address)"),
            let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
            let host = parts.host, !host.isEmpty
        else { throw .invalidAddress }
        parts.scheme = scheme
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        for page in ["/index.html", "/portal.php", "/server/load.php"] where parts.path.hasSuffix(page) {
            parts.path.removeLast(page.count)
        }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let portal = parts.url else { throw .invalidAddress }

        let digits = mac.uppercased().filter { !$0.isWhitespace && !":-.".contains($0) }
        guard digits.count == 12, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { throw .invalidMAC }
        self.portal = portal
        self.mac = stride(from: 0, to: 12, by: 2).map { String(digits.dropFirst($0).prefix(2)) }.joined(separator: ":")
    }

    public var withoutEncryption: StalkerAccount? {
        guard var parts = URLComponents(url: portal, resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = "http"
        return parts.string.flatMap { try? StalkerAccount(portal: $0, mac: mac) }
    }

    /// Portalın kurulduğu klasör. Adres genelde bunun altındaki `/c` sayfasını gösterir.
    var base: String {
        let text = portal.absoluteString
        return text.hasSuffix("/c") ? String(text.dropLast(2)) : text
    }

    /// Sunucular aynı arayüzü farklı adreslerde sunar.
    var endpoints: [String] {
        let load = "\(base)/server/load.php"
        let page = "\(base)/portal.php"
        return base.hasSuffix("/stalker_portal") ? [load, page] : [page, load, "\(base)/stalker_portal/server/load.php"]
    }
}

extension StalkerAccount: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String { "StalkerAccount(gizli)" }
    public var debugDescription: String { description }
}
