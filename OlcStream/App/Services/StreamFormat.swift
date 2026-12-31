import AVFoundation
import CoreMedia
import StreamCore

/// Açık yayının gerçek görüntü ve ses biçimi: "4K", "Dolby Vision", "Dolby Atmos".
/// Dosya adına bakılmaz, yalnızca yayının kendi bilgisi okunur.
enum StreamFormat {
    static func size(_ size: CGSize) -> String? {
        let (width, height) = (max(size.width, size.height), min(size.width, size.height))
        if width >= 3200 || height >= 2000 { return "4K" }
        if width >= 1800 || height >= 1000 { return "Full HD" }
        if width >= 1200 || height >= 700 { return "HD" }
        return width > 0 ? "SD" : nil
    }

    static func range(of format: CMFormatDescription) -> String? {
        let dolby: Set<FourCharCode> = [kCMVideoCodecType_DolbyVisionHEVC, 0x6476_6865]
        if dolby.contains(CMFormatDescriptionGetMediaSubType(format)) { return "Dolby Vision" }
        let transfer = CMFormatDescriptionGetExtension(
            format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
        switch transfer {
        case String(kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ): return "HDR10"
        case String(kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG): return "HLG"
        default: return nil
        }
    }

    static func sound(of format: CMAudioFormatDescription) -> String? {
        // Atmos, Dolby Digital Plus'ın içinde ayrı bir biçim olarak bildirilir ("ec+3").
        if format.audioFormatList.contains(where: { $0.mASBD.mFormatID == 0x6563_2B33 }) { return "Dolby Atmos" }
        guard let stream = format.audioStreamBasicDescription else { return nil }
        let name: String? =
            switch stream.mFormatID {
            case kAudioFormatAC3: "Dolby Digital"
            case kAudioFormatEnhancedAC3: "Dolby Digital Plus"
            default: nil
            }
        return sound(codec: name, channels: Int(stream.mChannelsPerFrame))
    }

    static func sound(codec: String?, channels: Int) -> String? {
        let layout: String? =
            switch channels {
            case 6: "5.1"
            case 8: "7.1"
            default: nil
            }
        let text = [codec, layout].compactMap { $0 }.joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    /// FFmpeg'in kodlama adından.
    static func sound(ffmpeg codec: String, profile: Int, channels: Int) -> String? {
        // 30, FFmpeg'in Atmos taşıyan Dolby Digital Plus ve TrueHD için kullandığı değerdir.
        if profile == 30, codec == "eac3" || codec == "truehd" { return "Dolby Atmos" }
        let name: String? =
            switch codec {
            case "ac3": "Dolby Digital"
            case "eac3": "Dolby Digital Plus"
            case "truehd": "Dolby TrueHD"
            case "dts": "DTS"
            default: nil
            }
        return sound(codec: name, channels: channels)
    }

    @MainActor
    static func facts(of item: AVPlayerItem?) -> StreamFacts {
        guard let item else { return StreamFacts() }
        var facts = StreamFacts(width: Int(item.presentationSize.width), height: Int(item.presentationSize.height))
        for track in item.tracks where track.isEnabled {
            guard let asset = track.assetTrack else { continue }
            let code = (asset.formatDescriptions.first).map { CMFormatDescriptionGetMediaSubType($0 as! CMFormatDescription) }
            if asset.mediaType == .video {
                // Yayın yeni açılırken ölçülen hız birkaç saniye 1 görünür.
                facts.frameRate = Double(track.currentVideoFrameRate >= 10 ? track.currentVideoFrameRate : asset.nominalFrameRate)
                facts.video = code.flatMap { StreamFacts.name(of: $0) }
            } else if asset.mediaType == .audio {
                facts.audio = code.flatMap { StreamFacts.name(of: $0) }
            }
        }
        if let event = item.accessLog()?.events.last {
            // İnen verinin süresine oranı yayının gerçek hızıdır, bağlantının hızı değil.
            if event.segmentsDownloadedDuration > 0, event.numberOfBytesTransferred > 0 {
                facts.bitrate = Double(event.numberOfBytesTransferred) * 8 / event.segmentsDownloadedDuration
            } else {
                facts.bitrate = max(event.indicatedBitrate, 0)
            }
        }
        return facts
    }

    @MainActor
    static func badges(of item: AVPlayerItem?) -> [String] {
        guard let item else { return [] }
        let formats = item.tracks.filter(\.isEnabled).compactMap(\.assetTrack).flatMap { track in
            track.formatDescriptions.map { $0 as! CMFormatDescription }
        }
        let video = formats.first { CMFormatDescriptionGetMediaType($0) == kCMMediaType_Video }
        let audio = formats.first { CMFormatDescriptionGetMediaType($0) == kCMMediaType_Audio }
        return [size(item.presentationSize), video.flatMap(range), audio.flatMap(sound(of:))].compactMap { $0 }
    }
}
