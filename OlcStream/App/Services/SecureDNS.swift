import Foundation
import Network
import StreamCore

/// Sunucu adlarının hangi DNS ile çözüleceği. Seçim bütün hesaplar için ortaktır.
enum SecureDNS: String, CaseIterable, Identifiable {
    case system = ""
    case adguard = "unfiltered.adguard-dns.com"
    case controlD = "freedns.controld.com"
    case dnsSB = "doh.dns.sb"
    case cloudflare = "cloudflare-dns.com"
    case google = "dns.google"
    case quad9 = "dns.quad9.net"
    case custom = "ozel"

    static let storageKey = "dns"
    static let customKey = "dnsOzelAdres"

    var id: Self { self }

    var name: String {
        switch self {
        case .system: tr("Sistem DNS'i")
        case .custom: tr("Özel DoH")
        default: rawValue
        }
    }

    /// DNS sunucusunun kendi adı da çözülmek zorunda kalmasın diye bilinen adresi.
    private var server: String? {
        switch self {
        case .adguard: "94.140.14.140"
        case .controlD: "76.76.2.0"
        case .dnsSB: "185.222.222.222"
        case .cloudflare: "1.1.1.1"
        case .google: "8.8.8.8"
        case .quad9: "9.9.9.9"
        case .system, .custom: nil
        }
    }

    private var address: URL? {
        switch self {
        case .system: nil
        case .custom: Self.customAddress(UserDefaults.standard.string(forKey: Self.customKey) ?? "")
        case .controlD: URL(string: "https://\(rawValue)/p0")
        default: URL(string: "https://\(rawValue)/dns-query")
        }
    }

    /// Yalnızca güvenli (https) adresler kabul edilir.
    static func customAddress(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text.contains("://") ? text : "https://\(text)"), url.scheme == "https",
            url.host?.contains(".") == true
        else { return nil }
        return url.path.isEmpty ? url.appending(path: "dns-query") : url
    }

    /// Kayıtlı seçimi uygulamanın kendi bağlantılarına uygular. AVPlayer sistemin ayrı bir
    /// sürecinde çalıştığı için yayınları telefonun kendi DNS'iyle açabilir.
    static func apply() {
        let choice = SecureDNS(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
        let context = NWParameters.PrivacyContext.default
        if let url = choice.address {
            let servers = choice.server.map { [NWEndpoint.hostPort(host: NWEndpoint.Host($0), port: 443)] } ?? []
            context.requireEncryptedNameResolution(true, fallbackResolver: .https(url, serverAddresses: servers))
        } else {
            context.requireEncryptedNameResolution(false, fallbackResolver: nil)
        }
        context.flushCache()
    }
}
