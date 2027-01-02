import Foundation
import StreamCore

/// Herkese açık hazır yayın akışları, ülke ülke. Bütün ülkeleri taşıyan tek dosya telefona sığmayacak kadar büyüktür.
struct GuideCountry: Identifiable, Hashable {
    let id: String
    /// Ülke değil tek bir kanalın akışıysa kanalın adı.
    var channel: String?
    let files: [String]

    var addresses: [String] { files.map { "https://epgshare01.online/epgshare01/epg_ripper_\($0).xml.gz" } }

    var name: String { channel ?? AppLanguage.locale.localizedString(forRegionCode: id) ?? id }

    var symbol: String {
        if channel != nil { return "⚽️" }
        return String(String.UnicodeScalarView(id.unicodeScalars.compactMap { Unicode.Scalar(127_397 + $0.value) }))
    }

    /// Türk kanalları başta aranır, aynı adlı yabancı kanalın akışı onların yerine geçmez.
    var isTurkish: Bool { id == "TR" || channel != nil }

    static let turkish = [
        GuideCountry(id: "TR", files: ["TR3", "TR1"]),
        GuideCountry(id: "SSPORTPLUS", channel: "S Sport Plus", files: ["SSPORTPLUS1"]),
    ]

    static let others: [GuideCountry] = [
        "AE1", "AL1", "AR1", "AT1", "AU1", "BA1", "BE2", "BG1", "BR1", "CA2", "CH1", "CY1", "CZ1", "DE1", "DK1", "ES1", "FI1", "FR1",
        "GR1", "HR1", "HU1", "IL1", "IN1", "IT1", "JP1", "KR1", "MX1", "NL1", "NO1", "PL1", "PT1", "RO1", "RS1", "SA2", "SE1", "UA1",
        "UK1", "US2",
    ].map { file in
        let code = String(file.prefix(2))
        return GuideCountry(id: code == "UK" ? "GB" : code, files: [file])
    }

    static func of(_ address: String) -> GuideCountry? { (turkish + others).first { $0.addresses.contains(address) } }
}
