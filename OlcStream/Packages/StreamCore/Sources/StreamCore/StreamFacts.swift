import Foundation

/// Oynatılan yayının ölçüleri. Oynatıcının bildirmediği alan boş kalır ve gösterilmez.
public struct StreamFacts: Equatable, Sendable {
    public var width = 0
    public var height = 0
    public var frameRate = 0.0
    /// Kısa adlar: "H.264", "AAC".
    public var video: String?
    public var audio: String?
    /// Saniyedeki bit.
    public var bitrate = 0.0

    public init(width: Int = 0, height: Int = 0, frameRate: Double = 0, video: String? = nil, audio: String? = nil, bitrate: Double = 0) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.video = video
        self.audio = audio
        self.bitrate = bitrate
    }

    /// "1920×1080", "25 FPS", "H.264", "AAC", "4,0 Mbps".
    public var labels: [String] { parts.map(\.label) }

    public enum Part: Hashable, Sendable { case size, rate, video, audio, bitrate }

    public struct Fact: Identifiable, Sendable {
        /// Yazının neyi anlattığı.
        public let id: Part
        public let label: String
    }

    /// Yazılar ve hangisinin neyi anlattığı.
    public var parts: [Fact] {
        var parts: [Fact] = []
        if width > 0, height > 0 { parts.append(Fact(id: .size, label: "\(width)×\(height)")) }
        if let knownRate { parts.append(Fact(id: .rate, label: tr("\(knownRate) FPS"))) }
        if let video { parts.append(Fact(id: .video, label: video)) }
        if let audio { parts.append(Fact(id: .audio, label: audio)) }
        if bitrate.isFinite, bitrate >= 10_000 {
            let tenths = Int((bitrate / 100_000).rounded())
            parts.append(Fact(id: .bitrate, label: tenths >= 1 ? tr("\(tenths / 10),\(tenths % 10) Mbps") : tr("\(Int(bitrate / 1000)) kbps")))
        }
        return parts
    }

    /// Ölçülen hız 25 ile 26 arasında oynar, yayının bilinen hızı yazılır.
    public var knownRate: Int? {
        guard frameRate.isFinite, frameRate >= 1, frameRate < 300 else { return nil }
        let known = [24.0, 25, 30, 50, 60].min { abs($0 - frameRate) < abs($1 - frameRate) } ?? frameRate
        return Int((abs(known - frameRate) <= 1.5 ? known : frameRate).rounded())
    }

    /// Dört harfli koddan ya da FFmpeg adından bilinen kısa ad.
    public static func name(of codec: String) -> String? {
        let code = codec.lowercased().filter { $0.isLetter || $0.isNumber }
        switch code {
        case "avc1", "avc3", "h264", "x264": return "H.264"
        case "hvc1", "hev1", "hevc", "h265", "dvh1", "dvhe": return "H.265"
        case "mp2v", "mpgv", "mpeg2video", "mp1v": return "MPEG-2"
        case "av01", "av1": return "AV1"
        case "vp09", "vp9": return "VP9"
        case "mp4a", "aac", "aach", "aacp", "aaclatm": return "AAC"
        case "ac3", "a52": return "AC-3"
        case "ec3", "eac3": return "E-AC-3"
        case "mp3": return "MP3"
        case "mp2", "mpga": return "MP2"
        case "opus": return "Opus"
        default: return nil
        }
    }

    public static func name(of code: UInt32, isLittleEndian: Bool = false) -> String? {
        let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (8 * $0)) }
        return name(of: String(decoding: isLittleEndian ? bytes : bytes.reversed(), as: UTF8.self))
    }
}
