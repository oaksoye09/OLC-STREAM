import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import MetalKit
import StreamCore
import SwiftUI
import VideoToolbox

/// Görüntü iyileştirme: kareler büyütülür, araya kare eklenir (`PictureBooster`, iOS 26), keskinleştirilir, renkleri canlandırılır.
enum PictureEnhancement {
    static let name = "Olc Enhance"
}

/// iPhone'un oynatıcısının ya da KSPlayer'ın görüntüsünü alıp iyileştirilmiş halini tam üstüne çizer.
/// Kare gelmezse (HDR, televizyona gönderme) gizli kalır, alttaki asıl görüntü görünür.
struct EnhancedVideo: UIViewRepresentable {
    let player: AVPlayer?
    /// Kareleri okunabilen gömülü oynatıcı. Verilirse `player` kullanılmaz.
    var embedded: (any EmbeddedPlayback)?
    /// Verilmezse görüntü esnetilmez, oranı dıştaki `PictureFrame` değiştirir.
    var ratio: PictureRatio?
    let plan: EnhancementPlan

    func makeCoordinator() -> Painter { Painter(player: player) }

    func makeUIView(context: Context) -> MTKView {
        Self.canvas(for: context.coordinator)
    }

    static func canvas(for painter: Painter) -> MTKView {
        let view = MTKView(frame: .zero, device: painter.device)
        view.isUserInteractionEnabled = false
        view.framebufferOnly = false
        view.preferredFramesPerSecond = 60
        view.backgroundColor = .clear
        // Boyutu değişince yerine yenisi çizilene kadar bozuk kare görünmesin.
        view.contentMode = .scaleAspectFit
        view.layer.opacity = 0
        view.delegate = painter
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.player = player
        context.coordinator.change(embedded)
        context.coordinator.change(ratio)
        context.coordinator.change(plan)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Painter) {
        view.isPaused = true
        view.delegate = nil
        coordinator.detach()
    }

    @MainActor
    final class Painter: NSObject, MTKViewDelegate {
        let device = MTLCreateSystemDefaultDevice()
        var player: AVPlayer?
        private var embedded: (any EmbeddedPlayback)?
        /// Oynatıcıdan alınan son kare. Çizilen, bunun çevrilmiş hali olabilir.
        private var original: CVPixelBuffer?
        private var transfer: VTPixelTransferSession?
        private var pool: CVPixelBufferPool?
        private var poolSize = CGSize.zero
        private var ratio: PictureRatio?
        private var plan = EnhancementPlan()
        private let queue: (any MTLCommandQueue)?
        private let context: CIContext?
        private let colors = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        private var output: AVPlayerItemVideoOutput?
        private weak var item: AVPlayerItem?
        private var frame: CVPixelBuffer?
        private var isBoosted = false
        /// İşlenmiş, görünme zamanını bekleyen kareler.
        private var ready: [TimedPicture] = []
        private var submit: ((TimedPicture) -> Void)?
        private var resetBooster: (() -> Void)?
        private var tuneBooster: ((EnhancementPlan) -> Void)?
        /// Kareler çipten geçiyor mu.
        private var boosts: Bool { submit != nil && plan.needsModels }
        /// Gömülü oynatıcının son karesinin zamanı ve karelerin arası.
        private var stamp = 0.0
        private var rhythm = 0.04
        /// Kareler bu kadar önceden alınır ki işlenirken ses görüntüden öne geçmesin.
        private static let lead = 0.12
        private var needsDrawing = false

        init(player: AVPlayer?) {
            self.player = player
            queue = device?.makeCommandQueue()
            context = queue.map { CIContext(mtlCommandQueue: $0, options: [.cacheIntermediates: false]) }
            super.init()
            startBooster()
        }

        private func startBooster() {
            #if !targetEnvironment(simulator)
            guard #available(iOS 26.0, *), PictureBooster.isSupported else { return }
            let booster = PictureBooster { [weak self] pictures in
                DispatchQueue.main.async { [weak self] in self?.receive(pictures) }
            } report: { height, isSmooth, pause, rate in
                DispatchQueue.main.async { BoostStatus.shared.update(height: height, isSmooth: isSmooth, pause: pause, rate: rate) }
            }
            submit = { booster.submit($0) }
            resetBooster = { booster.reset() }
            tuneBooster = { booster.tune(addsFrames: $0.addsFrames, enlarges: $0.enlarges, favoursMotion: $0.color == .dynamic) }
            #endif
        }

        private func receive(_ pictures: [TimedPicture]) {
            guard item != nil || embedded != nil else { return }
            ready.append(contentsOf: pictures)
            ready.sort { $0.time < $1.time }
        }

        /// Zamanı gelen son kareyi öne alır.
        private func advance(to now: CMTime) {
            // Yayında geri ya da ileri atlanınca eski kareler beklemesin.
            ready.removeAll { ($0.time - now).seconds > 2 }
            guard let index = ready.lastIndex(where: { $0.time <= now }) else { return }
            frame = ready[index].buffer
            isBoosted = ready[index].isBoosted
            ready.removeFirst(index + 1)
            needsDrawing = true
        }

        func change(_ ratio: PictureRatio?) {
            guard ratio != self.ratio else { return }
            self.ratio = ratio
            needsDrawing = true
        }

        func change(_ embedded: (any EmbeddedPlayback)?) {
            guard embedded !== self.embedded else { return }
            self.embedded?.showEarly(0)
            self.embedded = embedded
            ready = []
            resetBooster?()
            stamp = 0
            original = nil
            frame = nil
        }

        func change(_ plan: EnhancementPlan) {
            guard plan != self.plan else { return }
            let old = self.plan
            self.plan = plan
            if old.addsFrames != plan.addsFrames || old.enlarges != plan.enlarges || old.color != plan.color { tuneBooster?(plan) }
            needsDrawing = true
        }

        func detach() {
            if let output { item?.remove(output) }
            output = nil
            item = nil
            embedded?.showEarly(0)
            embedded = nil
            original = nil
            frame = nil
            ready = []
            resetBooster?()
        }

        private func follow(_ next: AVPlayerItem?) {
            guard next !== item else { return }
            detach()
            guard let next else { return }
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ])
            next.add(output)
            self.output = output
            item = next
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsDrawing = true }

        func draw(in view: MTKView) {
            // iPhone arka plandaki uygulamaya ekran çipini kullandırmaz.
            guard UIApplication.shared.applicationState != .background else { return }
            if let embedded { return draw(embedded, in: view) }
            guard let player else { return hide(view) }
            follow(player.currentItem)
            guard !player.isExternalPlaybackActive, let output else { return hide(view) }
            let time = output.itemTime(forHostTime: CACurrentMediaTime())
            let wanted = !boosts ? time : output.itemTime(forHostTime: CACurrentMediaTime() + Self.lead)
            var shown = CMTime.invalid
            if output.hasNewPixelBuffer(forItemTime: wanted),
                let next = output.copyPixelBuffer(forItemTime: wanted, itemTimeForDisplay: &shown)
            {
                if boosts, let submit, shown.isNumeric, !Self.isHDR(next) {
                    submit(TimedPicture(buffer: next, time: shown))
                } else {
                    ready = []
                    frame = next
                    isBoosted = false
                    needsDrawing = true
                }
            }
            if time.isNumeric { advance(to: time) }
            guard let frame, !Self.isHDR(frame) else { return hide(view) }
            guard needsDrawing, paint(frame, in: view) else { return }
            needsDrawing = false
            if view.layer.opacity == 0 { view.layer.opacity = 1 }
        }

        private func draw(_ embedded: any EmbeddedPlayback, in view: MTKView) {
            // Küçük pencere açıkken ekranda oynatıcının kendi yazısı durur.
            guard !embedded.isFloating, let next = embedded.pixels, !Self.isHDR(next) else {
                original = nil
                embedded.showEarly(0)
                return hide(view)
            }
            // Kareler çipten geçerken geçen süre kadar önce istenir, ses görüntüden öne geçmez.
            embedded.showEarly(boosts ? Self.lead : 0)
            let now = CACurrentMediaTime()
            if next !== original {
                original = next
                if let picture = readable(next) {
                    if boosts, let submit {
                        submit(TimedPicture(buffer: picture, time: CMTime(seconds: due(now, in: embedded), preferredTimescale: 90_000)))
                    } else {
                        ready = []
                        frame = picture
                        isBoosted = false
                        needsDrawing = true
                    }
                }
            }
            advance(to: CMTime(seconds: now, preferredTimescale: 90_000))
            guard let frame else { return hide(view) }
            guard needsDrawing, paint(frame, in: view) else { return }
            needsDrawing = false
            if view.layer.opacity == 0 { view.layer.opacity = 1 }
        }

        /// Karenin görüneceği an. Oynatıcı kareleri ekranın ritmine yuvarlayarak verir, araları yayının kendi hızına göre eşitlenir.
        private func due(_ now: Double, in embedded: any EmbeddedPlayback) -> Double {
            let rate = embedded.facts.frameRate
            if rate >= 10, rate <= 120 { rhythm = 1 / rate }
            let expected = stamp + rhythm
            stamp = abs(expected - now - Self.lead) < 0.06 ? expected : now + Self.lead
            return stamp
        }

        /// Yazılımla çözülen kareler Core Image'ın okuyamayabileceği düzende gelir, bilinen düzene çevrilir.
        private func readable(_ picture: CVPixelBuffer) -> CVPixelBuffer? {
            let known = [
                kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelFormatType_32BGRA,
            ]
            if known.contains(CVPixelBufferGetPixelFormatType(picture)) { return picture }
            let size = CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
            if transfer == nil { VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer) }
            if pool == nil || size != poolSize {
                pool = nil
                poolSize = size
                let shape: [String: Any] = [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                    kCVPixelBufferWidthKey as String: Int(size.width),
                    kCVPixelBufferHeightKey as String: Int(size.height),
                    kCVPixelBufferMetalCompatibilityKey as String: true,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                ]
                CVPixelBufferPoolCreate(nil, nil, shape as CFDictionary, &pool)
            }
            guard let transfer, let pool else { return nil }
            var result: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &result)
            guard let result, VTPixelTransferSessionTransferImage(transfer, from: picture, to: result) == noErr else { return nil }
            CVBufferPropagateAttachments(picture, result)
            return result
        }

        private func hide(_ view: MTKView) {
            if view.layer.opacity != 0 { view.layer.opacity = 0 }
        }

        /// HDR'nin parlaklığı bu yolda kaybolur, o yayınlara dokunulmaz.
        private static func isHDR(_ frame: CVPixelBuffer) -> Bool {
            let transfer = CVBufferCopyAttachment(frame, kCVImageBufferTransferFunctionKey, nil) as? String
            return transfer == kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String
                || transfer == kCVImageBufferTransferFunction_ITU_R_2100_HLG as String
        }

        private func paint(_ frame: CVPixelBuffer, in view: MTKView) -> Bool {
            let screen = view.drawableSize
            let source = CIImage(cvPixelBuffer: frame)
            guard screen.width > 0, screen.height > 0, source.extent.width > 0, source.extent.height > 0,
                let context, let commands = queue?.makeCommandBuffer(), let drawable = view.currentDrawable
            else { return false }
            let place = target(of: source.extent.size, on: screen)
            let across = place.width / source.extent.width
            let down = place.height / source.extent.height

            let bigger = CIFilter.lanczosScaleTransform()
            bigger.inputImage = source
            bigger.scale = Float(down)
            bigger.aspectRatio = Float(across / down)
            var picture = bigger.outputImage
            if plan.sharpens {
                let sharper = CIFilter.sharpenLuminance()
                sharper.inputImage = picture
                // Büyütülmüş kare zaten nettir, fazlası kenarlarda çizgi bırakır.
                sharper.sharpness = 0.6 * plan.sharpness.factor * (isBoosted ? 0.5 : 1)
                sharper.radius = 2
                picture = sharper.outputImage
            }
            if plan.color != .off {
                let factor = plan.colorStrength.factor
                let livelier = CIFilter.vibrance()
                livelier.inputImage = picture
                livelier.amount = min(max(plan.color.saturation, 0) * 1.5 * factor, 0.8)
                let deeper = CIFilter.colorControls()
                deeper.inputImage = livelier.outputImage
                deeper.contrast = 1
                deeper.saturation = 1 + plan.color.saturation * 0.3 * factor
                deeper.brightness = 0
                picture = deeper.outputImage.map { Self.deepened($0, by: plan.color.contrast * factor) }
            }
            guard let picture else { return false }

            let bounds = CGRect(origin: .zero, size: screen)
            let result = picture
                .transformed(by: CGAffineTransform(translationX: place.minX, y: place.minY))
                .composited(over: CIImage(color: .black))
                .cropped(to: bounds)
            context.render(result, to: drawable.texture, commandBuffer: commands, bounds: bounds, colorSpace: colors)
            commands.present(drawable)
            commands.commit()
            return true
        }

        /// Kontrast S eğrisiyle artar: siyah ve beyaz yerinde kalır, arası açılır.
        /// `colorControls` kontrastı doğrusal ışıkta uygular, karanlık sahnede gölgeleri düz siyaha indirirdi.
        private static func deepened(_ picture: CIImage, by amount: Float) -> CIImage {
            let bend = CGFloat(min(max(amount * 2, 0), 0.4))
            guard bend > 0 else { return picture }
            let curve = CIVector(x: 0, y: 1 - bend, z: 3 * bend, w: -2 * bend)
            return picture
                .applyingFilter("CILinearToSRGBToneCurve")
                .applyingFilter(
                    "CIColorPolynomial",
                    parameters: ["inputRedCoefficients": curve, "inputGreenCoefficients": curve, "inputBlueCoefficients": curve])
                .applyingFilter("CISRGBToneCurveToLinear")
        }

        /// Alttaki görüntüyle aynı yer: ortada, sığdırılmış ya da "Uzat"ta bütün ekran.
        private func target(of picture: CGSize, on screen: CGSize) -> CGRect {
            let shown = embedded?.videoSize ?? item?.presentationSize ?? .zero
            let shape = shown.width > 0 && shown.height > 0 ? shown : picture
            if let ratio, ratio == .stretch || (ratio == .fit && ratio.scale(video: shape, screen: screen) != CGSize(width: 1, height: 1)) {
                return CGRect(origin: .zero, size: screen)
            }
            return AVMakeRect(aspectRatio: shape, insideRect: CGRect(origin: .zero, size: screen))
        }
    }
}
