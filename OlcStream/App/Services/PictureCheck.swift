import Foundation
import UIKit

/// Ses gelip görüntü gelmeyen yayını birkaç saniyede anlar, böylece sıradaki oynatıcıya geçilebilir.
@MainActor
enum PictureCheck {
    /// Görüntüsü gelmeyen yayın en çok bu kadar başka oynatıcıyla denenir. Yalnızca sesi olan yayın boşuna dolaştırılmaz.
    static let tries = 2

    /// VLC gösterdiği kareleri saniyede bir bildirir, ona biraz daha süre tanınır.
    static func limit(for engine: PlayerEngine) -> Double { engine == .vlc ? 2.5 : 1.5 }

    /// `seconds` kadar oynayıp görüntü vermediyse `false`. İptal edilirse ya da anlaşılamazsa `nil`.
    /// Duvar saatine değil yayının ilerlemesine bakılır, yavaş bağlantıda sağlam video atlanmasın.
    /// `needsTime` kapalıysa süre bildirmeyen yayında altı saniye beklenir.
    static func arrives(
        within seconds: Double, needsTime: Bool, time: @MainActor () -> Double, hasPicture: @MainActor () -> Bool
    ) async -> Bool? {
        var moved = 0.0
        var last = time()
        for _ in 0..<60 {
            if hasPicture() { return true }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return nil }
            // Arka planda görüntü çizilmez.
            guard UIApplication.shared.applicationState != .background else { return nil }
            let now = time()
            // Sarma ilerleme sayılmaz.
            if now > last, now - last < 1.5 { moved += now - last }
            last = now
            if moved >= seconds { return hasPicture() }
        }
        if hasPicture() { return true }
        return needsTime ? nil : false
    }
}
