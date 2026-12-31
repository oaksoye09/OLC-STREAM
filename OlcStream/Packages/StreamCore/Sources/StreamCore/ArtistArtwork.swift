import Foundation

/// Çalan radyo şarkısının sanatçı görseli: iTunes Search API. Anahtar istemez.
/// Önce "sanatçı - şarkı" tek aramada bulunur; sonuç adı eşleşirse albüm kapağı kullanılır
/// (iTunes sanatçı görseli vermez, şarkı aramaları albüm kapağı döner). Bulunamazsa aynı sanatçının
/// başka şarkısı aranır. Hiçbiri olmazsa nil.
public struct ArtistArtwork: Sendable {
    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    public func artwork(for artist: String, title: String) async -> URL? {
        let artistKey = Self.key(artist)
        guard !artistKey.isEmpty else { return nil }
        // Tek arama: sanatçı + şarkı. Eşleşen sonucun kapağı.
        if let url = await find(term: "\(artist) \(title)", by: [artist, title]) { return url }
        // Sanatçının başka bir şarkısı: kapak yine sanatçıya ait olur.
        if let url = await find(term: artist, by: [artist]) { return url }
        return nil
    }

    /// iTunes aranana benzeyen bir şey bulamazsa ilgisiz şarkılar döner: yalnızca şarkıcısı tutan sonuç alınır.
    /// Bazı radyolar şarkı ile şarkıcıyı ters sırada gönderir, bu yüzden iki ad da denenir.
    private func find(term: String, by names: [String]) async -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "5"),
            URLQueryItem(name: "country", value: "tr"),
        ]
        guard let url = components?.url else { return nil }
        do {
            let data = try await http.data(for: HTTPRequest(url: url))
            let answer = try JSONDecoder().decode(Answer.self, from: data)
            for result in answer.results {
                guard let artist = result.artistName, names.contains(where: { Self.isSame(artist, $0) }) else { continue }
                if let artwork = result.artworkUrl100, let sized = Self.bigger(artwork) {
                    return sized
                }
            }
        } catch {
            return nil
        }
        return nil
    }

    /// Biri öbürünün içinde bütün sözcükleriyle geçiyorsa aynıdır: "Murat Boz" ile "Murat Boz feat. Ebru Gündeş".
    static func isSame(_ first: String, _ second: String) -> Bool {
        func words(_ text: String) -> String {
            " " + text.searchKey.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        }
        let (first, second) = (words(first), words(second))
        guard first.count > 2, second.count > 2 else { return false }
        return first.contains(second) || second.contains(first)
    }

    /// 100x100 kapağı 600x600 yapar.
    static func bigger(_ text: String) -> URL? {
        let big = text.replacingOccurrences(of: "100x100", with: "600x600")
        return URL(string: big)
    }

    /// Arama için sadeleştirilmiş anahtar: fazla boşluk ve büyük/küçük harf farkı yok.
    static func key(_ text: String) -> String {
        text.lowercased(with: Locale(identifier: "tr_TR")).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private struct Answer: Decodable {
        struct Result: Decodable {
            let artistName: String?
            let trackName: String?
            let artworkUrl100: String?
        }
        let results: [Result]
    }
}
