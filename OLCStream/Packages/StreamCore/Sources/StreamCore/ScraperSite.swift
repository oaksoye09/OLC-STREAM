import Foundation

/// Kullanıcının eklediği film/dizi sitesi. Sayfaları uygulama kendisi okur; eklenti gerekmez.
/// Ana sayfadaki kategoriler bölüm olur, her kategori de kendi sayfasının bağlantılarıyla dolar.
public enum ScraperSite {
    /// Bir kategoride okunan en fazla bağlantı. Bazı sitelerin listeleri sonsuza kadar sürer.
    public static let maximumItems = 120

    /// Sitenin adresini normalize eder: şema yoksa https ekler, sonda eğik çizgiyi kaldırır.
    public static func address(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let withScheme = text.contains("://") ? text : "https://" + text
        guard let url = URL(webAddress: withScheme), let host = url.host(), !host.isEmpty else { return nil }
        return base(of: url)
    }

    /// Alan adı ve varsa yol; sorgu ve parça atılır.
    public static func base(of url: URL) -> URL? {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.query = nil
        parts?.fragment = nil
        var path = parts?.percentEncodedPath ?? ""
        while path.hasSuffix("/") { path.removeLast() }
        parts?.percentEncodedPath = path
        return parts?.url
    }

    /// Sitenin gösterilecek adı: alan adındaki "www." ve ".com" gibi sonek çıkarılır.
    public static func name(of url: URL) -> String {
        let host = url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
        let labels = host.split(separator: ".").map(String.init)
        let base = labels.count > 1 ? labels[labels.count - 2] : (labels.first ?? host)
        return base.prefix(1).uppercased() + base.dropFirst()
    }

    /// Sayfadaki menü kategori bağlantıları (/filmler, /diziler). İçerik bağlantıları yolda tür taşır
    /// (/film/bir, /dizi/uc); menü bağlantısı tek parçalı ya da kategori sayfasının kendisidir.
    public static func isMenuLink(_ path: String, categoryPaths: Set<String> = []) -> Bool {
        let key = path.lowercased()
        guard key.hasPrefix("/"), !key.dropFirst().contains("/") else { return false }
        let only = String(key.dropFirst())
        if categoryPaths.contains(key) { return true }
        if ["filmler", "diziler"].contains(only) || only.hasSuffix("filmler") || only.hasSuffix("diziler") { return true }
        return false
    }

    /// Ana sayfa veya bir kategori sayfasından bağlantıları ve başlıkları çıkarır.
    public static func items(fromHTML html: String, base: URL, categoryID: String = "site") -> [MediaItem] {
        var result: [MediaItem] = []
        var seen = Set<String>()
        let pattern = #"<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        let range = NSRange(location: 0, length: ns.length)
        for match in regex.matches(in: html, options: [], range: range) {
            guard match.numberOfRanges > 2 else { continue }
            let href = ns.substring(with: match.range(at: 1))
            let inner = ns.substring(with: match.range(at: 2))
            let name = clean(inner)
            guard !name.isEmpty, name.count > 1, name.count < 100 else { continue }
            guard let link = resolve(href, base: base) else { continue }
            let key = link.absoluteString + "|" + name
            guard seen.insert(key).inserted else { continue }
            let kind = guessKind(href: href)
            let id = "\(kind.rawValue)-\(link.absoluteString)"
            result.append(
                MediaItem(
                    id: id,
                    kind: kind,
                    name: name,
                    artworkURL: nil,
                    categoryID: categoryID,
                    addonID: link.absoluteString
                ))
            if result.count >= maximumItems { break }
        }
        return result
    }

    /// Kategori adı olabilecek bağlantı metinleri.
    public static func categoryRelevant(_ name: String) -> Bool {
        let key = name.lowercased()
        let words = ["film", "dizi", "animasyon", "belgesel", "yerli", "yabancı", "yeni", "popüler"]
        return words.contains { key.contains($0) }
    }

    /// HTML etiketlerini, fazla boşlukları ve yaygın varlıkları temizler; boşsa nil.
    public static func cleanText(_ html: String) -> String? {
        let noTags = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        let decoded = noTags
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        let text = decoded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func clean(_ html: String) -> String {
        cleanText(html) ?? ""
    }

    private static func resolve(_ href: String, base: URL) -> URL? {
        guard let url = URL(string: href, relativeTo: base)?.absoluteURL else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        guard let host = url.host(), host == base.host() else { return nil }
        let path = url.path.lowercased()
        if path.hasSuffix(".jpg") || path.hasSuffix(".jpeg") || path.hasSuffix(".png") || path.hasSuffix(".gif")
            || path.hasSuffix(".css") || path.hasSuffix(".js") || path.hasSuffix(".xml") || path.hasSuffix(".zip")
        {
            return nil
        }
        return url
    }

    private static func guessKind(href: String) -> MediaKind {
        let text = href.lowercased()
        if text.contains("dizi") || text.contains("series") || text.contains("bolum") || text.contains("sezon") {
            return .series
        }
        return .movie
    }
}
