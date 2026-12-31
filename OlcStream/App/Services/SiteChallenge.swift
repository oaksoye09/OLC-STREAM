import UIKit
import StreamCore
import WebKit

/// Sitelerin Cloudflare doğrulamasını ("Just a moment...") uygulama içi gizli bir web görünümüyle aşar.
/// Doğrulama sayfası JS ister; HTTP istemcisi geçemez. Doğrulanınca alınan çerezler toplanır ve
/// site bu çerezlerle okunur. Çerezler host başına saklanır, bir sonraki istekte yeniden doğrulama gerekmez.
@MainActor
final class SiteChallenge: NSObject, SiteChallengeSolving, WKNavigationDelegate {
    static let shared = SiteChallenge()

    private static let storageKey = "siteCloudflareCookies"

    /// Host başına geçerli çerez satırları (Set-Cookie biçiminden ad=değer...).
    private var cookies: [String: [String]] = [:]
    private var waiting: [(url: URL, cookie: String?, done: (Bool) -> Void)] = []
    private var pending: (url: URL, cookie: String?, done: (Bool) -> Void)?
    private var startedAt: Date?
    private var timer: Timer?
    private var window: UIWindow?
    /// Doğrulama geçildikten sonra pencerede kalan sayfanın HTML'i.
    private var captured: String?
    /// Doğrulama tamamlanınca URLSession ile aynı çerezleri kullanmak için uygulamanın ortak deposu.
    private let store = WKWebsiteDataStore.default()
    private lazy var web: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        view.navigationDelegate = self
        view.isHidden = true
        return view
    }()

    private override init() {
        super.init()
        cookies = (UserDefaults.standard.dictionary(forKey: Self.storageKey) as? [String: [String]]) ?? [:]
        Self.sharedBox.replace(cookies)
        // Doğrulamanın kullandığı çerezler URLSessionFetcher'ın ortak URLSession çerez deposuna da yazılır.
        for (host, lines) in cookies {
            let domain = host.contains(".") ? host : host + ".local"
            for line in lines {
                let first = line.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
                let text = first.trimmingCharacters(in: .whitespaces)
                let parts = text.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2,
                    let cookie = HTTPCookie(properties: [
                        .domain: "." + domain, .path: "/", .name: String(parts[0]), .value: String(parts[1]),
                        .secure: "TRUE", .expires: Date().addingTimeInterval(7 * 24 * 60 * 60),
                    ])
                else { continue }
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
    }

    private func saveCookies() {
        UserDefaults.standard.set(cookies, forKey: Self.storageKey)
        Self.sharedBox.replace(cookies)
    }

    /// Sitenin ana sayfası doğrulamayı geçene kadar bekler. Geçemediyse false.
    nonisolated func solve(_ base: URL) async -> Bool {
        await open(base, cookie: nil)
    }

    nonisolated func cookie(for url: URL) async -> String? {
        await cookieHeader(for: url)
    }

    /// Doğrulaması geçilmiş sayfanın HTML'i: çerez istemciye geçemediyse site bu sayfayla okunur.
    nonisolated func pageHTML(for url: URL) async -> String? {
        await captured
    }

    /// Çerezle açık: doğrulama tartışmasız geçer; yeni çerezler de toplanır.
    func open(_ url: URL, cookie: String?) async -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased()) else { return false }
        return await withCheckedContinuation { continuation in
            waiting.append((url: url, cookie: cookie, done: { continuation.resume(returning: $0) }))
            step()
        }
    }

    /// Uygulama kilitlenince ya da arka plana geçince doğrulama yarıda kalmasın.
    func cancel() {
        finish(ok: false)
    }

    /// Bir adres için saklanan çerezler.
    nonisolated func cookieHeader(for url: URL) -> String? {
        let host = (url.host() ?? "").lowercased()
        let lines = Self.box().read(host: Self.key(host))
        let pairs = lines.compactMap { line -> String? in
            let first = line.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let text = first.trimmingCharacters(in: .whitespaces)
            return text.contains("=") ? text : nil
        }
        return pairs.isEmpty ? nil : pairs.joined(separator: "; ")
    }

    private func syncToHTTPCookieStorage(host: String, lines: [String]) {
        let domain = host.lowercased().replacingOccurrences(of: "www.", with: "")
        for line in lines {
            let first = line.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let parts = first.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                let cookie = HTTPCookie(properties: [
                    .domain: "." + domain, .path: "/", .name: String(parts[0]), .value: String(parts[1]),
                    .secure: "TRUE", .expires: Date().addingTimeInterval(7 * 24 * 60 * 60),
                ])
            else { continue }
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    /// Çerez kutusu: ağ iş parçacığından da okunabilir (NSLock).
    nonisolated final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var saved: [String: [String]] = [:]

        func read(host: String) -> [String] {
            lock.lock(); defer { lock.unlock() }
            return saved[host] ?? []
        }

        func replace(_ next: [String: [String]]) {
            lock.lock(); defer { lock.unlock() }
            saved = next
        }
    }

    nonisolated private static let sharedBox = Box()
    nonisolated private static func box() -> Box { sharedBox }

    nonisolated private static func key(_ host: String) -> String {
        host.lowercased().replacingOccurrences(of: "www.", with: "")
    }

    nonisolated private func name(of line: String) -> String {
        String(line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
    }

    private func step() {
        guard pending == nil, !waiting.isEmpty else { return }
        let item = waiting.removeFirst()
        pending = item
        startedAt = Date()
        captured = nil
        showWindow()
        var request = URLRequest(url: item.url)
        if let cookie = item.cookie { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        web.load(request)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard pending != nil, let startedAt else { return }
        // Doğrulama genelde 2-8 saniyede geçer; 25 saniyeyi aşarsa verilmez.
        if Date().timeIntervalSince(startedAt) > 25 { finish(ok: false) }
    }

    private var tries = 0

    private func finish(ok: Bool) {
        guard let item = pending else { return }
        timer?.invalidate()
        timer = nil
        if !ok, tries < 1 {
            tries += 1
            waiting.insert(item, at: 0)
            pending = nil
            step()
            return
        }
        tries = 0
        if ok {
            let host = item.url.host()?.lowercased() ?? ""
            store.httpCookieStore.getAllCookies { [weak self] all in
                var lines: [String] = []
                for cookie in all where host.hasSuffix(cookie.domain.replacingOccurrences(of: ".", with: "")) {
                    lines.append("\(cookie.name)=\(cookie.value); Path=\(cookie.path); Secure")
                }
                DispatchQueue.main.async {
                    guard let self, !lines.isEmpty else { return }
                    let key = Self.key(host)
                    var existing = self.cookies[key] ?? []
                    for line in lines {
                        existing.removeAll { self.name(of: $0) == self.name(of: line) }
                        existing.append(line)
                    }
                    self.cookies[key] = existing
                    self.saveCookies()
                    self.syncToHTTPCookieStorage(host: host, lines: lines)
                }
            }
        }
        pending = nil
        if waiting.isEmpty { hideWindow() }
        item.done(ok)
        step()
    }

    /// Doğrulama penceresinin son halini saklar (HTML), çerez geçmezse yedek olarak kullanılır.

    private func showWindow() {
        guard window == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let frame = scene.screen.bounds
        let hidden = UIWindow(windowScene: scene)
        hidden.frame = frame
        hidden.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue - 0.01)
        hidden.isUserInteractionEnabled = false
        hidden.rootViewController = UIViewController()
        web.frame = hidden.rootViewController?.view.bounds ?? frame
        hidden.rootViewController?.view.addSubview(web)
        hidden.makeKeyAndVisible()
        web.isHidden = false
        window = hidden
    }

    private func hideWindow() {
        window?.isHidden = true
        window = nil
    }
}

extension SiteChallenge {
    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            guard self.pending != nil else { return }
            do {
                let evaluated = try await webView.evaluateJavaScript("document.title")
                guard self.pending != nil else { return }
                let title = evaluated as? String ?? ""
                let lower = title.lowercased()
                let challenge = lower.contains("just a moment") || lower.contains("attention required")
                if !challenge {
                    // Sayfanın son HTML'i çerez geçmezse yedek olarak saklanır.
                    self.captured = (try? await webView.evaluateJavaScript("document.documentElement.outerHTML")) as? String
                    self.finish(ok: true)
                } else if let startedAt = self.startedAt, Date().timeIntervalSince(startedAt) > 20 {
                    self.finish(ok: false)
                } else {
                    // Doğrulama geçince sayfa kendisi bir daha yüklenir; onu bekle.
                    self.waitForPass()
                }
            } catch {
                self.finish(ok: false)
            }
        }
    }

    /// Cloudflare doğrulama sayfası geçince kendisi yeniden yönlenir; bazen yalnız sayfa başlığı değişir.
    private func waitForPass() {
        let started = startedAt ?? Date()
        Task { @MainActor [weak self] in
            while let self, self.pending != nil {
                try? await Task.sleep(for: .seconds(1))
                guard self.pending != nil else { return }
                let title = (try? await self.web.evaluateJavaScript("document.title")) as? String ?? ""
                let lower = title.lowercased()
                if !lower.contains("just a moment") && !lower.contains("attention required") {
                    self.captured = (try? await self.web.evaluateJavaScript("document.documentElement.outerHTML")) as? String
                    self.finish(ok: true)
                    return
                }
                if Date().timeIntervalSince(started) > 25 {
                    self.finish(ok: false)
                    return
                }
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            // Yönlendirmeleri beklerken sayfa yüklenemedi; asıl hata değil.
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            self.finish(ok: false)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            guard (error as NSError).code != NSURLErrorCancelled else { return }
            self.finish(ok: false)
        }
    }
}
