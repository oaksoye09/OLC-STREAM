import Foundation

/// Uygulamanın dili. Yazılar kodda Türkçe durur, öteki diller `App/Diller/dil-<kod>.json` dosyalarından gelir.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = ""
    case turkish = "tr"
    case english = "en"
    case german = "de"
    case spanish = "es"
    case russian = "ru"
    case arabic = "ar"
    case portuguese = "pt"
    case bulgarian = "bg"

    public static let key = "uygulamaDili"
    public var id: String { rawValue }

    /// Dilin kendi adı: yanlış dile geçen de kendininkini bulur.
    public var name: String {
        switch self {
        case .system: tr("Sistem dili")
        case .turkish: "Türkçe"
        case .english: "English"
        case .german: "Deutsch"
        case .spanish: "Español"
        case .russian: "Русский"
        case .arabic: "العربية"
        case .portuguese: "Português"
        case .bulgarian: "Български"
        }
    }

    public var isRightToLeft: Bool { self == .arabic }

    /// Telefonun dillerinden ilk bilinen. Hiçbiri yoksa İngilizce.
    public static func preferred(_ languages: [String]) -> AppLanguage {
        for language in languages {
            let code = language.prefix { $0 != "-" && $0 != "_" }.lowercased()
            if let known = AppLanguage(rawValue: code), known != .system { return known }
        }
        return .english
    }

    /// Şu an kullanılan dil, hiçbir zaman `.system` değildir.
    public static var current: AppLanguage { Phrasebook.shared.language }

    /// Tarih ve sayıların yazılacağı yer.
    public static var locale: Locale { Phrasebook.shared.locale }

    /// Pazartesiden başlayarak günlerin baş harfleri.
    public static var weekdayLetters: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let days = calendar.veryShortStandaloneWeekdaySymbols
        return Array(days.dropFirst() + days.prefix(1))
    }

    /// Seçilen dili uygular. `folder`, çeviri dosyalarının bulunduğu klasördür.
    public static func use(_ choice: AppLanguage, folder: URL?, phoneLanguages: [String] = Locale.preferredLanguages) {
        let language = choice == .system ? preferred(phoneLanguages) : choice
        var words: [String: String] = [:]
        if language != .turkish, let file = folder?.appendingPathComponent("dil-\(language.rawValue).json"),
            let data = try? Data(contentsOf: file)
        {
            words = (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        }
        Phrasebook.shared.set(language, words)
    }
}

/// Seçili dilin yazıları. Ekranlar ve arka plan işleri aynı anda okuyabilir.
private final class Phrasebook: @unchecked Sendable {
    static let shared = Phrasebook()
    private let lock = NSLock()
    private var words: [String: String] = [:]
    private var chosen = AppLanguage.turkish
    private var place = Locale(identifier: "tr_TR")

    var language: AppLanguage { lock.withLock { chosen } }
    var locale: Locale { lock.withLock { place } }

    func set(_ language: AppLanguage, _ words: [String: String]) {
        lock.withLock {
            self.words = words
            chosen = language
            place = Locale(identifier: language == .turkish ? "tr_TR" : language.rawValue)
        }
    }

    func text(_ key: String) -> String? { lock.withLock { words[key] } }
}

/// İçine değer konabilen yazı. Anahtarında değerlerin yerinde {1}, {2} durur: çeviri sıralarını değiştirebilir.
public struct Phrase: ExpressibleByStringInterpolation, Sendable {
    public struct StringInterpolation: StringInterpolationProtocol, Sendable {
        var key = ""
        var values: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) {
            key.reserveCapacity(literalCapacity + interpolationCount * 3)
        }

        public mutating func appendLiteral(_ literal: String) { key += literal }

        public mutating func appendInterpolation<T>(_ value: T) {
            values.append(String(describing: value))
            key += "{\(values.count)}"
        }

        /// Büyük sayılar gruplanır (25.431), yıl gibi kısa olanlar olduğu gibi kalır.
        public mutating func appendInterpolation(_ value: Int) {
            values.append(abs(value) < 10_000 ? String(value) : value.formatted(.number.locale(AppLanguage.locale)))
            key += "{\(values.count)}"
        }
    }

    let key: String
    let values: [String]

    public init(stringLiteral value: String) { (key, values) = (value, []) }
    public init(stringInterpolation: StringInterpolation) {
        (key, values) = (stringInterpolation.key, stringInterpolation.values)
    }

    /// {1} gibi yerlere değerleri koyar. Değerin içindeki süslü ayraca dokunmaz.
    static func fill(_ pattern: String, _ values: [String]) -> String {
        if values.isEmpty { return pattern }
        var text = ""
        var rest = pattern[...]
        while let open = rest.firstIndex(of: "{") {
            text += rest[..<open]
            let inside = rest[rest.index(after: open)...]
            if let close = inside.firstIndex(of: "}"), let number = Int(inside[..<close]), values.indices.contains(number - 1) {
                text += values[number - 1]
                rest = inside[inside.index(after: close)...]
            } else {
                text += "{"
                rest = inside
            }
        }
        return text + rest
    }
}

/// Yazının seçili dildeki hali. Çevirisi yoksa Türkçesi.
public func tr(_ phrase: Phrase) -> String {
    Phrase.fill(Phrasebook.shared.text(phrase.key) ?? phrase.key, phrase.values)
}

/// Kodda sabit olarak durmayan (türün adı gibi) bir yazının seçili dildeki hali.
public func translated(_ text: String) -> String { Phrasebook.shared.text(text) ?? text }

extension RawRepresentable where RawValue == String {
    /// Kaydı Türkçe adıyla tutulan seçeneklerin ekranda görünen adı.
    public var shownValue: String { translated(rawValue) }
}
