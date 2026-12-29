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

    static func isShown(in item: AVPlayerItem) async -> Bool {
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: 960, kCVPixelBufferHeightKey as String: 540,
        ])
        item.add(output)
        defer { item.remove(output) }
        for _ in 0..<15 {
            if let buffer = output.copyPixelBuffer(forItemTime: item.currentTime(), itemTimeForDisplay: nil) {
                return await isNotice(.buffer(buffer))
            }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
        }
        return false
    }

    static func isShown(in playback: VLCPlayback) async -> Bool {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("kare-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        playback.saveFrame(to: file)
        for _ in 0..<15 {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false }
            if let source = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetStatus(source) == .statusComplete,
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            {
                return await isNotice(.image(image))
            }
        }
        return false
    }

    /// Kare tek bir işe verilir, başka yerde değiştirilmez.
    private enum Frame: @unchecked Sendable {
        case buffer(CVPixelBuffer)
        case image(CGImage)
    }

    private static func isNotice(_ frame: Frame) async -> Bool {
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
            guard (try? handler.perform([request])) != nil else { return false }
            return OffAir.isNotice((request.results ?? []).compactMap { $0.topCandidates(1).first?.string })
        }.value
    }
}
