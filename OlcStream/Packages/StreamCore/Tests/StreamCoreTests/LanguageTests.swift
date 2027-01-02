import Foundation
import Testing

@testable import StreamCore

struct LanguageTests {
    @Test func picksThePhonesFirstKnownLanguage() {
        #expect(AppLanguage.preferred(["tr-TR", "en-US"]) == .turkish)
        #expect(AppLanguage.preferred(["fr-FR", "de-DE"]) == .german)
        #expect(AppLanguage.preferred(["pt_BR"]) == .portuguese)
        #expect(AppLanguage.preferred(["ja-JP"]) == .english)
        #expect(AppLanguage.preferred([]) == .english)
    }

    @Test func putsValuesWhereTheTranslationWantsThem() {
        #expect(Phrase.fill("{2} of {1}", ["5", "3"]) == "3 of 5")
        #expect(Phrase.fill("{1}", ["{2}", "x"]) == "{2}")
        #expect(Phrase.fill("a {b} {9} {", ["1"]) == "a {b} {9} {")
        #expect(tr("\(3) kategori, \("x") gizli") == "3 kategori, x gizli")
    }

    /// Every translation file holds the same texts and keeps the places of the values.
    @Test func translationsAreComplete() throws {
        let folder = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "App/Diller")
        var tables: [String: [String: String]] = [:]
        for language in AppLanguage.allCases where language != .system && language != .turkish {
            let data = try Data(contentsOf: folder.appending(path: "dil-\(language.rawValue).json"))
            tables[language.rawValue] = try JSONDecoder().decode([String: String].self, from: data)
        }
        #expect(tables.count == 7)
        let english = try #require(tables["en"])
        #expect(english.count > 2000)
        for (language, table) in tables {
            #expect(Set(table.keys) == Set(english.keys), "\(language)")
            for (key, text) in table {
                #expect(!text.isEmpty, "\(language): \(key)")
                for number in 1...9 where key.contains("{\(number)}") != text.contains("{\(number)}") {
                    Issue.record("\(language): \(key)")
                }
            }
        }
    }
}
