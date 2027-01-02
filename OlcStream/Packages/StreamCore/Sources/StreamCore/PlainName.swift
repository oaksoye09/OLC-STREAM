import Foundation

extension String {
    private static let countryTags: Set<String> = Set(Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 })
        .union(["UK", "EN", "TUR", "USA", "ENG", "GER", "FRA", "ITA", "ESP"])

    private static let qualityTags: Set<String> = [
        "4k", "8k", "uhd", "fhd", "hd", "sd", "qhd", "fullhd", "2160p", "1440p", "1080p", "720p", "576p", "480p", "hevc", "h264", "h265", "h.264",
        "h.265", "x264", "x265", "hdr", "hdr10", "50fps", "60fps",
    ]

    /// "TR: Ad FHD", "|US| Ad 4K" yerine "Ad". Yalnızca baştaki ülke ve sondaki kalite etiketi silinir.
    public func withoutTags() -> String {
        var text = self[...].drop(while: \.isWhitespace)
        while let rest = Self.afterCountry(text) { text = rest }
        var words = text.split(whereSeparator: \.isWhitespace)
        let marks = CharacterSet(charactersIn: "()[]|")
        while words.count > 1, let last = words.last {
            let word = last.trimmingCharacters(in: marks)
            guard word.isEmpty || word == "-" || Self.qualityTags.contains(word.lowercased()) else { break }
            // "TRT 4K" kanalın kendi adıdır.
            if words.count == 2, ["4k", "8k", "uhd"].contains(word.lowercased()) { break }
            words.removeLast()
        }
        let name = words.joined(separator: " ")
        return name.contains { $0.isLetter || $0.isNumber } ? name : self
    }

    /// Ad ülke etiketiyle başlıyorsa kalanı. "IT" gibi gerçek adlar bozulmasın diye etiketin ardında ayraç aranır.
    private static func afterCountry(_ text: Substring) -> Substring? {
        let opening = text.first.flatMap { ["|": "|", "[": "]", "(": ")"][$0] as Character? }
        let body = opening == nil ? text : text.dropFirst().drop(while: \.isWhitespace)
        let tag = body.prefix { $0.isLetter }
        guard countryTags.contains(String(tag)) else { return nil }
        let rest = body[tag.endIndex...].drop(while: \.isWhitespace)
        guard let mark = rest.first, opening.map({ $0 == mark }) ?? [":", "|"].contains(mark) else { return nil }
        let name = rest.dropFirst().drop { $0.isWhitespace || $0 == "|" || $0 == ":" || $0 == "-" }
        return name.isEmpty ? nil : name
    }
}
