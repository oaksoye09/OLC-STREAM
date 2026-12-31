import AVFoundation
import Foundation
import UIKit

public enum AetherPhase: Sendable {
    case opening, playing, paused, ended, failed
}

public struct AetherTrack: Sendable {
    public let id: Int
    public let name: String
    public let language: String?
    public let codec: String
    public let channels: Int
    public let isAtmos: Bool
    public let isSelected: Bool

    public init(
        id: Int, name: String, language: String?, codec: String, channels: Int, isAtmos: Bool, isSelected: Bool
    ) {
        self.id = id
        self.name = name
        self.language = language
        self.codec = codec
        self.channels = channels
        self.isAtmos = isAtmos
        self.isSelected = isSelected
    }
}

/// AetherEngine'in uygulamaya açılan yüzü.
@MainActor
public protocol AetherPlayer: AnyObject {
    var view: UIView { get }
    var phase: AetherPhase { get }
    var time: Double { get }
    /// Canlı yayında sıfırdır.
    var length: Double { get }
    /// Kare olmayan noktalar hesaba katılmış boyut.
    var videoSize: CGSize { get }
    var codedSize: (width: Int, height: Int) { get }
    var frameRate: Double { get }
    var bitrate: Double { get }
    var videoCodec: String? { get }
    /// Ekrana giden parlaklık biçimi.
    var range: String? { get }
    var audioTracks: [AetherTrack] { get }
    var subtitles: [AetherTrack] { get }

    func open(_ url: URL, headers: [String: String])
    func play()
    func pause()
    func stop()
    func seek(to seconds: Double)
    func setMuted(_ isMuted: Bool)
    func setRate(_ rate: Float)
    func selectAudio(_ id: Int)
    func selectSubtitle(_ id: Int?)
    func refreshCaptions()

    /// Görüntüyü iPhone'un oynatıcısı gösteriyorsa odur.
    var systemPlayer: AVPlayer? { get }
    /// Verilen görünümü videonun üstüne, altyazının altına koyar.
    func putOverVideo(_ cover: UIView)

    /// Küçük pencere. Görüntü gelmeden `canFloat` yanlıştır.
    var canFloat: Bool { get }
    var isFloating: Bool { get }
    /// Son denemede iPhone'un verdiği neden.
    var floatError: String? { get }
    func setFloatsByItself(_ value: Bool)
    func startFloating()
    func stopFloating()
}

public protocol AetherFactory: AnyObject {
    @MainActor static func make() -> (any AetherPlayer)?
}

/// Oynatıcı adıyla bulunur. Uygulama AetherCore'u doğrudan alırsa onun FFmpeg başlıkları da gelir ve
/// KSPlayer'ın FFmpeg başlıklarıyla çakışıp derlemeyi durdurur.
@MainActor
public func makeAetherPlayer() -> (any AetherPlayer)? {
    (NSClassFromString("OLCAetherFactory") as? any AetherFactory.Type)?.make()
}
