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
        let home = try await page(at: base)
        if ScraperSite.items(fromHTML: home, base: base).isEmpty, Self.isChallenge(home) {
            // Cloudflare doğrulaması geçmedi; kullanıcıya bunun doğrulama sayfası olduğu söylenebilsin.
            throw SourceError.cloudflare
        }
        let categories = categories(in: home)
        // Menü bağlantıları (/filmler, /diziler) ve kategorilere ait sayfa yolları içerik sayılmaz.
        let categoryPaths = Set(categories.compactMap { URL(string: $0.id)?.path.lowercased() })
        let links = ScraperSite.items(fromHTML: home, base: base).filter { item in
            guard let url = URL(string: item.addonID ?? ""),
                case let path = url.path.lowercased(),
                !path.isEmpty, path != "/"
            else { return true }
            return !ScraperSite.isMenuLink(path, categoryPaths: categoryPaths)
        }
        var sections: [Catalog.Section] = []
        var covered = Set<String>()

        for category in categories {
            guard let url = URL(string: category.id) else { continue }
            do {
                let html = try await page(at: url)
                let items = ScraperSite.items(fromHTML: html, base: base, categoryID: category.id)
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

    /// Sayfayı okur; Cloudflare doğrulaması (403/451/503, "Just a moment...") döndüyse beklemeden sonra
    /// yeniden dener (2, 4, 8 sn). Başarısızsa 403 ya da 451 yerine Cloudflare hatası verir.
    private func page(at url: URL) async throws -> String {
        var last: String?
        for delay in [0, 2, 4, 8] {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            do {
                let html = String(decoding: try await http.data(for: Self.siteRequest(url)), as: UTF8.self)
                if !Self.isChallenge(html) { return html }
                last = html
            } catch SourceError.httpStatus(let code) where [403, 451, 503].contains(code) {
                if delay == 8 { throw SourceError.cloudflare }
            }
        }
        if let last { return last }
        throw SourceError.cloudflare
    }

    /// Cloudflare arkasındaki siteler tarayıcı isteği ister; düz isteğe 403 verip "Just a moment..." sayfası gönderir.
    public static func siteRequest(_ url: URL) -> HTTPRequest {
        HTTPRequest(
            url: url,
            headers: [
                "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
                "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                "Accept-Language": "tr-TR,tr;q=0.9,en;q=0.8",
            ])
    }

    /// Cloudflare doğrulama sayfası: "Just a moment...", cf_chl_opt, cf-challenge. 
    public static func isChallenge(_ html: String) -> Bool {
        let lower = html.lowercased()
        return lower.contains("<title>just a moment") || lower.contains("cf-challenge") || lower.contains("cf_chl_opt")
    }
}
