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
        let home = try await html(at: base)
        let links = ScraperSite.items(fromHTML: home, base: base)
        let categories = discoverCategories(home: home)
        var sections: [Catalog.Section] = []
        var covered = Set<String>()

        if !categories.isEmpty {
            let site = self
            let http = self.http
            let results = await withTaskGroup(of: (Int, Result<Catalog.Section, any Error>).self) { group in
                for (index, category) in categories.enumerated() {
                    guard let url = URL(string: category.id) else { continue }
                    let path = category.id
                    let name = category.name
                    group.addTask {
                        do {
                            let page = try await site.html(at: url, http: http)
                            let items = ScraperSite.items(fromHTML: page, base: site.base)
                                .filter { $0.kind == kind }
                            let section = Catalog.Section(
                                category: MediaCategory(id: path, name: name), items: items)
                            return (index, .success(section))
                        } catch {
                            return (index, .failure(error))
                        }
                    }
                }
                var results: [Int: Result<Catalog.Section, any Error>] = [:]
                for await (index, result) in group { results[index] = result }
                return categories.indices.compactMap { results[$0] }
            }
            for result in results {
                guard let section = try? result.get(), !section.items.isEmpty else { continue }
                sections.append(section)
                section.items.forEach { covered.insert($0.id) }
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
        return Catalog(categories: sections.map(\.category), items: sections.flatMap(\.items))
    }

    /// Menüdeki film/dizi kategorisi bağlantıları: aynı yol bir kez, en fazla 12.
    private func discoverCategories(home: String) -> [MediaCategory] {
        let linkPattern = #"<a[^>]+href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive]) else { return [] }
        let ns = home as NSString
        let range = NSRange(location: 0, length: ns.length)
        var seen = Set<String>()
        var result: [MediaCategory] = []
        for match in regex.matches(in: home, options: [], range: range) where match.numberOfRanges > 2 {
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

    private func html(at url: URL) async throws -> String {
        try await html(at: url, http: http)
    }

    private func html(at url: URL, http: any HTTPFetching) async throws -> String {
        let data = try await http.data(from: url)
        return String(decoding: data, as: UTF8.self)
    }
}
