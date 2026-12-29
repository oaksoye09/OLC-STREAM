import Foundation

/// Hesapların kategori adlarında geçen dizi ve film platformları. İçerik yalnızca kullanıcının kendi hesaplarından gelir.
public enum Platform: String, CaseIterable, Sendable {
    case netflix = "Netflix"
    case prime = "Prime Video"
    case disney = "Disney+"
    case hbo = "HBO Max"
    case apple = "Apple TV+"
    case blutv = "BluTV"
    case exxen = "Exxen"
    case gain = "GAİN"
    case tod = "TOD"
    case tabii = "tabii"
    case paramount = "Paramount+"
    case hulu = "Hulu"
    case discovery = "discovery+"
    case mubi = "MUBI"
    case tvplus = "TV+"
    case puhu = "puhutv"
    case bein = "beIN CONNECT"

    /// Aksansız ve küçük harfli, art arda gelen tam kelimeler.
    private var names: [[String]] {
        switch self {
        case .netflix: [["netflix"]]
        case .prime: [["prime"], ["primevideo"], ["amazon"]]
        case .disney: [["disney"], ["disneyplus"]]
        case .hbo: [["hbo"], ["hbomax"]]
        case .apple: [["apple"], ["appletv"]]
        case .blutv: [["blutv"], ["blu", "tv"]]
        case .exxen: [["exxen"]]
        case .gain: [["gain"], ["gaintv"]]
        case .tod: [["tod"], ["todtv"]]
        case .tabii: [["tabii"]]
        case .paramount: [["paramount"], ["paramountplus"]]
        case .hulu: [["hulu"]]
        case .discovery: [["discovery"], ["discoveryplus"]]
        case .mubi: [["mubi"]]
        case .tvplus: [["turkcell"], ["tvplus"]]
        case .puhu: [["puhu"], ["puhutv"]]
        case .bein: [["bein"], ["beinconnect"]]
        }
    }

    /// "TR | NETFLIX DİZİLERİ" gibi bir kategori adındaki platformlar.
    public static func all(in text: String) -> [Platform] {
        let words = text.searchKey.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return allCases.filter { platform in
            platform.names.contains { name in
                words.indices.contains { words[$0...].starts(with: name) }
            }
        }
    }
}
