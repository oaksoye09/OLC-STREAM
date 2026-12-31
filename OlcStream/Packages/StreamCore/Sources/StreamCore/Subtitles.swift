import Foundation

/// SRT dosyasından okunan altyazı.
public struct Subtitle: Equatable, Sendable {
    public struct Cue: Equatable, Sendable {
        public let start: Double
        public let end: Double
        public let text: String
    }

    /// Başlangıç saatine göre sıralıdır.
    public let cues: [Cue]

    /// Zamanı okunamayan bölümler atlanır.
    public init(srt: String) {
        let lines = srt.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        var cues: [Cue] = []
        var index = 0
        while index < lines.count {
            defer { index += 1 }
            guard let (start, end) = Self.times(in: lines[index]), end > start else { continue }
            var text: [String] = []
            while index + 1 < lines.count, !lines[index + 1].allSatisfy(\.isWhitespace) {
                index += 1
                text.append(Self.plain(lines[index]))
            }
            let joined = text.filter { !$0.isEmpty }.joined(separator: "\n")
            if !joined.isEmpty { cues.append(Cue(start: start, end: end, text: joined)) }
        }
        self.cues = cues.sorted { $0.start < $1.start }
    }

    /// SRT veya VTT dosyası. Eski Türkçe altyazılar UTF-8 yerine Windows kodlamasıyla kaydedilmiştir.
    public init?(file data: Data) {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1254) else {
            return nil
        }
        self.init(srt: text)
        if cues.isEmpty { return nil }
    }

    /// O anda görünen yazı. Üst üste binen bölümlerden en son başlayanı gösterilir.
    public func text(at time: Double) -> String? { cue(at: time)?.text }

    public func cue(at time: Double) -> Cue? {
        var low = 0
        var high = cues.count
        while low < high {
            let middle = (low + high) / 2
            if cues[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0, cues[low - 1].end > time else { return nil }
        return cues[low - 1]
    }

    /// Sesli okunacak hâli: "[kapı çalar]", "(müzik)" gibi açıklamalar, müzik işaretleri ve konuşma çizgileri okunmaz.
    public static func spoken(_ text: String) -> String {
        text.replacingOccurrences(of: "\\[[^\\]]*\\]|\\([^)]*\\)|[♪♫#]", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -–—\t")) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// "00:01:02,500 --> 00:01:04,000"
    private static func times(in line: Substring) -> (Double, Double)? {
        guard let arrow = line.range(of: "-->"), let start = seconds(line[..<arrow.lowerBound]),
            let end = seconds(line[arrow.upperBound...])
        else { return nil }
        return (start, end)
    }

    private static func seconds(_ text: Substring) -> Double? {
        // Saatin ardından ekrandaki yeri yazılmış olabilir.
        guard let clock = text.split(separator: " ").first else { return nil }
        let parts = clock.replacingOccurrences(of: ",", with: ".").split(separator: ":").map { Double($0) }
        // VTT dosyasında saat yazılmayabilir.
        guard parts.count == 2 || parts.count == 3, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    /// `<i>` ve `{\an8}` gibi biçim işaretlerini siler.
    private static func plain(_ line: Substring) -> String {
        line.replacingOccurrences(of: "<[^>]*>|\\{\\\\[^}]*\\}", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

public struct SubtitleOption: Hashable, Identifiable, Sendable {
    public let id: String
    /// Altyazının hangi sürüme göre hazırlandığı. Boş olabilir.
    public let release: String
    /// ISO 639-2 kodu: "tur", "eng".
    public let language: String
    public let url: URL
}

/// OpenSubtitles altyazıları, Stremio'nun anahtar istemeyen açık adresinden.
public struct SubtitleDirectory: Sendable {
    /// Listenin başında gelen diller.
    private static let firstLanguages = ["tur", "eng"]
    private static let limitPerLanguage = 15
    private let http: any HTTPFetching

    public init(http: any HTTPFetching) {
        self.http = http
    }

    /// Türkçeler başta, sonra İngilizceler. `imdbID`, "tt" ile başlayan kimliktir.
    public func options(imdbID: String, episode: WatchProgress.EpisodeMark? = nil) async throws -> [SubtitleOption] {
        let id = episode.map { "\(imdbID):\($0.season):\($0.number)" } ?? imdbID
        let address = "https://opensubtitles-v3.strem.io/subtitles/\(episode == nil ? "movie" : "series")/\(id.percentEncoded).json"
        guard let url = URL(string: address) else { throw SourceError.invalidAddress }
        let data = try await http.data(from: url)
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw SourceError.unexpectedResponse }
        let byLanguage = Dictionary(grouping: answer.subtitles.elements.map(\.option), by: \.language)
        let others = byLanguage.keys.filter { !Self.firstLanguages.contains($0) }.sorted()
        return (Self.firstLanguages + others).flatMap { byLanguage[$0]?.prefix(Self.limitPerLanguage) ?? [] }
    }

    public func subtitle(_ option: SubtitleOption) async throws -> Subtitle {
        guard let subtitle = Subtitle(file: try await http.data(from: option.url)) else {
            throw SourceError.unexpectedResponse
        }
        return subtitle
    }

    private struct Answer: Decodable { let subtitles: LossyList<Entry> }

    private struct Entry: Decodable {
        let option: SubtitleOption

        private enum CodingKeys: String, CodingKey { case id, url, lang, movieReleaseName, subtitleFileName }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = values.text(.id), let url = values.webURL(.url), let language = values.text(.lang) else {
                throw SourceError.unexpectedResponse
            }
            option = SubtitleOption(
                id: id, release: values.text(.movieReleaseName) ?? values.text(.subtitleFileName) ?? "",
                language: language, url: url)
        }
    }
}
