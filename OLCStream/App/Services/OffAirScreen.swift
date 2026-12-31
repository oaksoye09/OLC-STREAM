import AVFoundation
import ImageIO
import StreamCore
import UIKit
import Vision

/// "Bu kanalda şu an yayın yok" ekranı veren kanallar kart sırasında, küçük pencerede ve taramada beklenmeden geçilir.
/// Görüntüden bir kare alınır, üstündeki yazı telefonda okunur, hiçbir yere gönderilmez.
@MainActor
enum OffAirScreen {
    /// Yayını olmadığı görülen kanallar. Bir süre sonra yeniden denenir.
    private static var known: [String: Date] = [:]

    static func isKnown(_ id: String) -> Bool {
        guard let seen = known[id] else { return false }
        return seen.timeIntervalSinceNow > -10 * 60
    }

    static func mark(_ id: String) { known[id] = .now }

    /// Bir karenin üstündeki yazı ve kareleri karşılaştırmaya yarayan küçük gri hâli.
    struct Look: Sendable {
        var isNotice = false
        var filler = OffAir.Filler.none
        var gray: [UInt8] = []
    }

    static func isShown(in item: AVPlayerItem) async -> Bool { await look(at: item)?.isNotice ?? false }

    static func isShown(in playback: VLCPlayback) async -> Bool { await look(at: playback)?.isNotice ?? false }

    /// Kare alınamazsa boştur.
    static func look(at item: AVPlayerItem) async -> Look? {
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: 960, kCVPixelBufferHeightKey as String: 540,
        ])
        item.add(output)
        defer { item.remove(output) }
        for _ in 0..<15 {
            if let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) {
                return await read(.buffer(buffer))
            }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return nil }
        }
        return nil
    }

    static func look(at playback: VLCPlayback) async -> Look? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("kare-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        playback.saveFrame(to: file)
        for _ in 0..<15 {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return nil }
            if let source = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetStatus(source) == .statusComplete,
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            {
                return await read(.image(image))
            }
        }
        return nil
    }

    static func look(at playback: KSPlayback) async -> Look? {
        guard let image = playback.frame else { return nil }
        return await read(.image(image))
    }

    /// Kare tek bir işe verilir, başka yerde değiştirilmez.
    private enum Frame: @unchecked Sendable {
        case buffer(CVPixelBuffer)
        case image(CGImage)
    }

    private nonisolated static func gray(_ frame: Frame) -> [UInt8] {
        let (width, height) = (32, 18)
        var pixels = [UInt8](repeating: 0, count: width * height)
        func draw(_ image: CGImage) {
            pixels.withUnsafeMutableBytes { bytes in
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
                context?.interpolationQuality = .medium
                context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
        switch frame {
        case .image(let image): draw(image)
        case .buffer(let buffer):
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            guard let image = context?.makeImage() else { return [] }
            draw(image)
        }
        return pixels
    }

    private static func read(_ frame: Frame) async -> Look {
        let isInBackground = UIApplication.shared.applicationState == .background
        return await Task.detached(priority: .utility) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let supported = (try? request.supportedRecognitionLanguages()) ?? []
            let wanted = ["tr-TR", "en-US"].filter(supported.contains)
            if !wanted.isEmpty { request.recognitionLanguages = wanted }
            // iPhone arka plandaki uygulamaya ekran çipini kullandırmaz.
            if isInBackground { request.usesCPUOnly = true }
            let handler =
                switch frame {
                case .buffer(let buffer): VNImageRequestHandler(cvPixelBuffer: buffer)
                case .image(let image): VNImageRequestHandler(cgImage: image)
                }
            var look = Look(gray: gray(frame))
            if (try? handler.perform([request])) != nil {
                let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                look.isNotice = OffAir.isNotice(lines)
                look.filler = OffAir.filler(lines)
            }
            return look
        }.value
    }
}
