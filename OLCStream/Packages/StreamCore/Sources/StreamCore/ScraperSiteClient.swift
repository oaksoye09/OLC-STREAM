import Foundation

/// Bir film/dizi sitesinin ana sayfasını ve menüdeki kategorilerini okur.
/// Eklenti protokolü yoktur; sitelerin ortak biçimi (menüdeki kategori bağlantıları, listelerdeki
/// `href` ve başlık) yeterlidir. Liste gelmeyen kategori diğerlerini engellemez.
public struct ScraperSiteClient: Sendable {
    public let base: URL
    public let name: String
    private let http: any HTTPFetching
    private let challenge: (any SiteChallengeSolving)?

    public init(url: URL, http: any HTTPFetching, challenge: (any SiteChallengeSolving)? = nil) {
        self.base = ScraperSite.base(of: url) ?? url
        self.name = ScraperSite.name(of: self.base)
        self.http = http
        self.challenge = challenge
    }

    /// Sayfayı okur. Cloudflare doğrulaması çıkarsa verilen çözücüyle bir kez aşmayı dener, sonra yeniden okur.
    private func page(at url: URL, solved: Bool) async throws -> String {
        // Önce saklanan çerezle dene; çerezler doğrulamadan sonra hazır olur.
        if let html = try await attempt(url, solved: solved, withCookie: true) { return html }
        if solved { throw SourceError.cloudflare }
        guard let challenge else { throw SourceError.cloudflare }
        // Doğrulama sayfasında JS çalıştırılır; tarayıcı sayfasının yanıtından doğrudan alınamaz.
        guard await challenge.solve(base) else { throw SourceError.cloudflare }
        // Doğrulama penceresi çerezi hemen kaydetmemiş olabilir; birkaç kez daha dene.
        for pass in 0..<3 {
            if pass > 0 { try? await Task.sleep(for: .milliseconds(250)) }
            if let html = try await attempt(url, solved: true, withCookie: true) { return html }
        }
        // Çerez yine istemciye geçmemişse doğrulama penceresinin sayfa içeriğini doğrudan al.
        if let html = await challenge.pageHTML(for: url), !Self.isChallenge(html) { return html }
        throw SourceError.cloudflare
    }

    /// Bir istek dener; Cloudflare doğrulaması gelirse nil döner, diğer hataları fırlatır.
    private func attempt(_ url: URL, solved: Bool, withCookie: Bool) async throws -> String? {
        do {
            let cookie = withCookie ? await challenge?.cookie(for: url) : nil
            let html = String(decoding: try await http.data(for: Self.siteRequest(url, cookie: cookie)), as: UTF8.self)
            return Self.isChallenge(html) ? nil : html
        } catch SourceError.httpStatus(let code) where [403, 451, 503].contains(code) {
            return nil
        } catch SourceError.httpStatus(let code) {
            throw SourceError.siteUnavailable(status: code)
        }
    }

    /// Ana sayfa ve menüdeki kategori sayfalarında bulunan filmler ve diziler.
    public func catalog(for kind: MediaKind) async throws -> Catalog {
        let home = try await page(at: base, solved: false)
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
                let html = try await page(at: url, solved: true)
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
    /// Site menüsünde görünen kategorilerin adları (Filmler, Diziler, Yerli Filmler...) bölüm adı olur.
    public static func categories(inHTML html: String, base: URL, maximum: Int = 12) -> [MediaCategory] {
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
            if result.count >= maximum { break }
        }
        return result
    }

    private func categories(in html: String) -> [MediaCategory] {
        Self.categories(inHTML: html, base: base)
    }

    /// Cloudflare arkasındaki siteler tarayıcı isteği ister; düz isteğe 403 verip "Just a moment..." sayfası gönderir.
    public static func siteRequest(_ url: URL, cookie: String? = nil) -> HTTPRequest {
        // Hdfilmcehennemi gibi siteler Cloudflare'de tarayıcı isteği ister; düz istekte JS doğrulamasına düşer.
        var headers = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "tr-TR,tr;q=0.9,en;q=0.8",
            "Sec-Fetch-Dest": "document",
            "Sec-Fetch-Mode": "navigate",
            "Sec-Fetch-Site": "none",
            "Upgrade-Insecure-Requests": "1",
        ]
        if let cookie { headers["Cookie"] = cookie }
        return HTTPRequest(
            url: url,
            headers: headers)
    }

    /// Cloudflare doğrulama sayfası: "Just a moment...", cf_chl_opt, cf-challenge. 
    public static func isChallenge(_ html: String) -> Bool {
        let lower = html.lowercased()
        return lower.contains("<title>just a moment") || lower.contains("cf-challenge") || lower.contains("cf_chl_opt")
    }
}

/// Cloudflare doğrulaması için köprü: uygulama bunu WKWebView ile sağlar; testler kendi taklidiyle verir.
public protocol SiteChallengeSolving: Sendable {
    /// Sitenin ana sayfası doğrulamayı geçene kadar bekler. Geçemediyse false.
    func solve(_ base: URL) async -> Bool
    /// Adres için doğrulamadan kalan çerez başlığı.
    func cookie(for url: URL) async -> String?
    /// Doğrulama penceresinin o anki sayfa içeriği (çerez istemciye geçemediyse kullanılır).
    func pageHTML(for url: URL) async -> String?
}
