import Foundation

/// Kuralı kullanıcının koyduğu film veya dizi listesi. İçeriği hesaplar yenilendikçe kendiliğinden değişir.
public struct SmartList: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: MediaKind
    /// Sıfırsa puana bakılmaz.
    public var minimumRating: Double = 0
    /// Boşsa bütün türler.
    public var genres: [Genre] = []
    public var firstYear: Int?
    public var lastYear: Int?
    public var onlyUltraHD = false
    /// Son kaç günde eklenenler. Sıfırsa eklenme gününe bakılmaz.
    public var addedWithinDays = 0
    /// Adında geçmesi gereken söz.
    public var word = ""
    public var order = Order.newest

    public enum Order: String, Codable, CaseIterable, Sendable {
        case newest = "Yeni eklenen"
        case rating = "Puan"
        case year = "Yapım yılı"
        case name = "Ad"
    }

    public init(id: UUID = UUID(), name: String, kind: MediaKind) {
        self.id = id
        self.name = name
        self.kind = kind
    }

    /// Kurallara uyanlar. Hesabın bildirmediği bilgi istenmişse o yapım listeye girmez.
    public func items(in catalog: Catalog, now: Date = .now) -> [MediaItem] {
        let matchingGenre = genres.isEmpty ? nil : Set(
            catalog.genres.filter { genres.contains($0.genre) }.flatMap { $0.items.map(\.id) })
        let words = word.searchKey.split(separator: " ")
        let oldest = addedWithinDays > 0 ? Int(now.timeIntervalSince1970) - addedWithinDays * 86400 : nil
        let needsYear = firstYear != nil || lastYear != nil || order == .year
        var found: [(item: MediaItem, year: Int)] = []
        for item in catalog.oncePerTitle(catalog.sections.flatMap(\.items)) {
            if minimumRating > 0, (item.rating ?? 0) < minimumRating { continue }
            if let matchingGenre, !matchingGenre.contains(item.id), Set(item.genres).isDisjoint(with: genres) { continue }
            if let oldest, (item.addedAt ?? 0) < oldest { continue }
            if onlyUltraHD, item.quality != .ultraHD { continue }
            if !words.isEmpty {
                let key = item.name.searchKey
                guard words.allSatisfy({ key.contains($0) }) else { continue }
            }
            let year = needsYear ? ProviderTitle(item.name).year : nil
            if let firstYear, (year ?? 0) < firstYear { continue }
            if let lastYear, (year ?? .max) > lastYear { continue }
            found.append((item, year ?? 0))
        }
        switch order {
        case .newest: found.sort { ($0.item.addedAt ?? 0) > ($1.item.addedAt ?? 0) }
        case .rating: found.sort { ($0.item.rating ?? 0) > ($1.item.rating ?? 0) }
        case .year: found.sort { $0.year > $1.year }
        case .name: return found.map(\.item).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return found.map(\.item)
    }
}

extension String {
    /// Kullanıcının istemediği sözler çıkarılmış ad. Geriye bir şey kalmazsa adın kendisi döner.
    public func removingWords(_ words: [String]) -> String {
        var text = self
        for word in words {
            let word = word.trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty else { continue }
            var start = text.startIndex
            while let range = text.range(
                of: word, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex)
            {
                // "HD", "HDR" içinden silinmez.
                let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
                let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
                let cutsStart = word.first.map { $0.isLetter || $0.isNumber } == true && before.map { $0.isLetter || $0.isNumber } == true
                let cutsEnd = word.last.map { $0.isLetter || $0.isNumber } == true && after.map { $0.isLetter || $0.isNumber } == true
                if cutsStart || cutsEnd {
                    start = range.upperBound
                    continue
                }
                let offset = text.distance(from: text.startIndex, to: range.lowerBound)
                text.removeSubrange(range)
                start = text.index(text.startIndex, offsetBy: offset)
            }
        }
        guard text != self else { return self }
        for empty in ["()", "[]", "( )", "[ ]"] { text = text.replacingOccurrences(of: empty, with: "") }
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " -|:•·_"))
        return text.contains { $0.isLetter || $0.isNumber } ? text : self
    }
}
