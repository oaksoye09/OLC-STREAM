import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Kullanıcının verdiği XMLTV dosyasındaki yayın akışı. Kanallar adlarından eşleşir.
public struct ProgrammeGuide: Codable, Sendable {
    private let programmes: [String: [Programme]]

    public var channelCount: Int { programmes.count }

    /// Yalnızca `window` içine değen programlar saklanır, dosyalar haftalarca akış taşıyabilir.
    public init(xmltv data: Data, window: DateInterval) throws {
        let reader = XMLTVReader(window: window)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        // Yarım inen dosyada o ana kadar okunanlar kullanılır.
        let isComplete = parser.parse()
        programmes = reader.result
        if programmes.isEmpty, !isComplete || reader.names.isEmpty { throw SourceError.unexpectedResponse }
    }

    public func programmes(for channel: String, after date: Date = .now) -> [Programme] {
        guard let key = channel.channelKey else { return [] }
        return (programmes[key] ?? []).filter { $0.end > date }
    }
}

extension Data {
    /// Gzip dosyasındaki sıkıştırılmış bölüm, başlığı ve sondaki denetim baytları atılmış. Gzip değilse `nil`.
    public var gzipBody: Data? {
        let bytes = [UInt8](prefix(64 * 1024))
        guard count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { return nil }
        let flags = bytes[3]
        var index = 10
        if flags & 4 != 0 {
            guard bytes.count > index + 2 else { return nil }
            index += 2 + Int(bytes[index]) + Int(bytes[index + 1]) << 8
        }
        // Dosya adı ve açıklama sıfırla biter.
        for flag: UInt8 in [8, 16] where flags & flag != 0 {
            guard index < bytes.count, let end = bytes[index...].firstIndex(of: 0) else { return nil }
            index = end + 1
        }
        if flags & 2 != 0 { index += 2 }
        guard index < count - 8 else { return nil }
        return Data(dropFirst(index).dropLast(8))
    }
}

private final class XMLTVReader: NSObject, XMLParserDelegate {
    private struct Entry {
        let channel: String
        let start: Date
        let end: Date
        var title = ""
    }

    private let window: DateInterval
    private(set) var names: [String: Set<String>] = [:]
    private var found: [String: [Programme]] = [:]
    private var channel: String?
    private var entry: Entry?
    private var text: String?

    init(window: DateInterval) {
        self.window = window
    }

    var result: [String: [Programme]] {
        var result: [String: [Programme]] = [:]
        for (id, list) in found {
            // "TRT1.tr" gibi kimlikler de kanalın adını taşır.
            var keys = names[id] ?? []
            if let key = String(id.split(separator: ".").first ?? "").channelKey { keys.insert(key) }
            let sorted = list.sorted { $0.start < $1.start }
            for key in keys where (result[key]?.count ?? 0) < sorted.count { result[key] = sorted }
        }
        return result
    }

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        switch name {
        case "channel": channel = attributes["id"]
        case "display-name" where channel != nil: text = ""
        case "programme":
            guard let id = attributes["channel"], let start = Self.date(attributes["start"]),
                let end = Self.date(attributes["stop"]), end > start, end > window.start, start < window.end
            else { return entry = nil }
            entry = Entry(channel: id, start: start, end: end)
        case "title" where entry?.title.isEmpty == true: text = ""
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text?.append(string)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "display-name":
            if let channel, let key = text?.channelKey { names[channel, default: []].insert(key) }
            text = nil
        case "title":
            if let text { entry?.title = text.trimmingCharacters(in: .whitespacesAndNewlines) }
            text = nil
        case "channel": channel = nil
        case "programme":
            if let entry, !entry.title.isEmpty {
                found[entry.channel, default: []].append(Programme(title: entry.title, start: entry.start, end: entry.end))
            }
            entry = nil
        default: break
        }
    }

    /// "20261228201500 +0300". Saat dilimi yoksa UTC sayılır. Dosyada yüz binlercesi olduğu için elle okunur.
    static func date(_ text: String?) -> Date? {
        guard let bytes = text.map({ Array($0.utf8) }) else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            guard range.upperBound <= bytes.count else { return nil }
            var value = 0
            for byte in bytes[range] {
                guard (48...57).contains(byte) else { return nil }
                value = value * 10 + Int(byte) - 48
            }
            return value
        }
        guard let year = number(0..<4), let month = number(4..<6), let day = number(6..<8), let hour = number(8..<10),
            let minute = number(10..<12), (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        // Miladi takvimde 1970'ten bu yana geçen gün.
        let shifted = month <= 2 ? year - 1 : year
        let era = shifted / 400
        let yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let days = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
        var seconds = days * 86_400 + hour * 3600 + minute * 60 + (number(12..<14) ?? 0)
        if let sign = bytes.indices.first(where: { $0 >= 12 && (bytes[$0] == 43 || bytes[$0] == 45) }),
            let hours = number(sign + 1..<sign + 3), let minutes = number(sign + 3..<sign + 5) {
            seconds -= (bytes[sign] == 43 ? 1 : -1) * (hours * 3600 + minutes * 60)
        }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }
}
