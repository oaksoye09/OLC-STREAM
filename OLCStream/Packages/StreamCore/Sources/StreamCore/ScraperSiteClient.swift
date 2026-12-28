import Foundation

/// Bir film/dizi sitesinin ana sayfasını ve menüdeki kategorilerini okur.
/// Eklenti protokolü yoktur; sitelerin ortak biçimi (menüdeki kategori bağlantıları, listelerdeki
/// `href` ve başlık) yeterlidir. Liste gelmeyen kategori diğerlerini engellemez.
public struct ScraperSiteClient: Sendable {
    public let base: URL
    public let name: String
    private let http: any HTTPFetching

    public init(url: URL, http: any HTTPFetching) {
        self.base = ScraperSite.base(of: url) ?? url
        self.name = ScraperSite.name(of: self.base)
        self.http = http
    }

    /// Ana sayfa ve menüdeki kategori sayfalarında bulunan filmler ve diziler.
    public func catalog(for kind: MediaKind) async throws -> Catalog {
        let home = try await text(at: base)
        let categories = categories(in: home)
        // Menü bağlantıları (/filmler, /diziler) ve kategorilere ait sayfa yolları içerik sayılmaz.
        let categoryPaths = Set(categories.compactMap { URL(string: $0.id)?.path.lowercased() })
        let links = ScraperSite.items(fromHTML: home, base: base).filter { item in
            guard let url = URL(string: item.addonID ?? ""),
                case let path = url.path.lowercased(),
                !path.isEmpty, path != "/"
            else { return true }
            return !ScraperSite.isMenuLink(path) && !categoryPaths.contains(path)
        }
        var sections: [Catalog.Section] = []
        var covered = Set<String>()

        for category in categories {
            guard let url = URL(string: category.id) else { continue }
            do {
                let page = try await text(at: url)
                let items = ScraperSite.items(fromHTML: page, base: base, categoryID: category.id)
                    .filter { item in
                        guard item.kind == kind else { return false }
                        guard let url = URL(string: item.addonID ?? "") else { return true }
                        return !ScraperSite.isMenuLink(url.path.lowercased())
                    }
                guard !items.isEmpty else { continue }
                sections.append(Catalog.Section(category: category, items: items))
                items.forEach { covered.insert($0.id) }
            } catch {
                // Yanıt vermeyen kategori diğerlerini engellemez.
                continue
            }
        }

        // Kategorilerde bulunmayan ana sayfa bağlantıları tek bir bölümde toplanır.
        let remaining = links.filter { !covered.contains($0.id) && $0.kind == kind }
        if !remaining.isEmpty {
            sections.insert(
                Catalog.Section(category: MediaCategory(id: "site", name: "Ana sayfa"), items: remaining),
                at: 0)
        }
        guard !sections.isEmpty else { throw SourceError.unexpectedResponse }
        return Catalog(
            categories: sections.map(\.category),
            items: sections.flatMap(\.items))
    }

    /// Menüdeki film/dizi kategorisi bağlantıları: aynı yol bir kez, en fazla 12.
    private func categories(in html: String) -> [MediaCategory] {
        let linkPattern = #"<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        let range = NSRange(location: 0, length: ns.length)
        var seen = Set<String>()
        var result: [MediaCategory] = []
        for match in regex.matches(in: html, options: [], range: range) where match.numberOfRanges > 2 {
            let href = ns.substring(with: match.range(at: 1))
            guard let name = ScraperSite.cleanText(ns.substring(with: match.range(at: 2))),
                ScraperSite.categoryRelevant(name),
                let link = URL(string: href, relativeTo: base)?.absoluteURL,
                link.host() == base.host(),
                let path = URLComponents(url: link, resolvingAgainstBaseURL: false)?.path,
                !path.isEmpty, path != "/"
            else { continue }
            let key = path.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(MediaCategory(id: link.absoluteString, name: name))
            if result.count >= 12 { break }
        }
        return result
    }

    private func text(at url: URL) async throws -> String {
        let data = try await http.data(from: url)
        return String(decoding: data, as: UTF8.self)
    }
}
