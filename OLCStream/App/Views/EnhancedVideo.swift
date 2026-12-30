import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import MetalKit
import StreamCore
import SwiftUI

/// Görüntü iyileştirme: kareler ekranın çözünürlüğüne büyütülür, keskinleştirilir, renkleri biraz canlandırılır.
/// Yayında olmayan ayrıntıyı eklemez.
enum PictureEnhancement {
    static let storageKey = "goruntuIyilestirme"
    static let name = "Görüntü iyileştirme"

    /// iPhone'un oynatıcısında renk ve netlik, VLC ile MDK'de yalnızca renk değişir. KSPlayer'da yoktur.
    @MainActor
    static func effect(in embedded: (any EmbeddedPlayback)?) -> String? {
        guard let embedded else { return "Renk ve netlik" }
        return embedded.canEnhance ? "Renk" : nil
    }
}

/// Açıkken dolu görünen düğme.
struct EnhanceButton: View {
    @Binding var isOn: Bool
    /// Neyi iyileştirdiği.
    let effect: String
    let showsName: Bool
    let pressed: () -> Void

    var body: some View {
        Button {
            pressed()
            withAnimation(.smooth(duration: 0.25)) { isOn.toggle() }
            FloatNotice.shared.show(isOn ? "\(effect) iyileştiriliyor" : "Görüntü iyileştirme kapandı", symbol: "sparkles", seconds: 2)
        } label: {
            if showsName {
                Label("İyileştir", systemImage: "sparkles")
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isOn ? .black : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white.opacity(isOn ? 0.95 : 0.2), in: .capsule)
            } else {
                Image(systemName: "sparkles").foregroundStyle(isOn ? Color.yellow : .white)
            }
        }
        .accessibilityLabel(PictureEnhancement.name)
        .accessibilityValue(isOn ? "Açık" : "Kapalı")
    }
}

/// iPhone'un oynatıcısının görüntüsünü alıp iyileştirilmiş halini tam üstüne çizer.
/// Kare gelmezse (HDR, televizyona gönderme) gizli kalır, alttaki asıl görüntü görünür.
struct EnhancedVideo: UIViewRepresentable {
    let player: AVPlayer
    /// Verilmezse görüntü esnetilmez, oranı dıştaki `PictureFrame` değiştirir.
    var ratio: PictureRatio?

    func makeCoordinator() -> Painter { Painter(player: player) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.isUserInteractionEnabled = false
        view.framebufferOnly = false
        view.preferredFramesPerSecond = 60
        view.backgroundColor = .clear
        // Boyutu değişince yerine yenisi çizilene kadar bozuk kare görünmesin.
        view.contentMode = .scaleAspectFit
        view.layer.opacity = 0
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.player = player
        context.coordinator.change(ratio)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Painter) {
        view.isPaused = true
        view.delegate = nil
        coordinator.detach()
    }

    @MainActor
    final class Painter: NSObject, MTKViewDelegate {
        let device = MTLCreateSystemDefaultDevice()
        var player: AVPlayer
        private var ratio: PictureRatio?
        private let queue: (any MTLCommandQueue)?
        private let context: CIContext?
        private let colors = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        private var output: AVPlayerItemVideoOutput?
        private weak var item: AVPlayerItem?
        private var frame: CVPixelBuffer?
        private var needsDrawing = false

        init(player: AVPlayer) {
            self.player = player
            queue = device?.makeCommandQueue()
            context = queue.map { CIContext(mtlCommandQueue: $0, options: [.cacheIntermediates: false]) }
        }

        func change(_ ratio: PictureRatio?) {
            guard ratio != self.ratio else { return }
            self.ratio = ratio
            needsDrawing = true
        }

        func detach() {
            if let output { item?.remove(output) }
            output = nil
            item = nil
            frame = nil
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
            follow(player.currentItem)
            guard !player.isExternalPlaybackActive, let output else { return hide(view) }
            let time = output.itemTime(forHostTime: CACurrentMediaTime())
            if output.hasNewPixelBuffer(forItemTime: time),
                let next = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
            {
                frame = next
                needsDrawing = true
            }
            guard let frame, !Self.isHDR(frame) else { return hide(view) }
            guard needsDrawing, paint(frame, in: view) else { return }
            needsDrawing = false
            if view.layer.opacity == 0 { view.layer.opacity = 1 }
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
            let sharper = CIFilter.sharpenLuminance()
            sharper.inputImage = bigger.outputImage
            sharper.sharpness = 0.6
            sharper.radius = 2
            let livelier = CIFilter.vibrance()
            livelier.inputImage = sharper.outputImage
            livelier.amount = 0.25
            let deeper = CIFilter.colorControls()
            deeper.inputImage = livelier.outputImage
            deeper.contrast = 1.04
            deeper.saturation = 1.04
            deeper.brightness = 0
            guard let picture = deeper.outputImage else { return false }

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

        /// Alttaki görüntüyle aynı yer: ortada, sığdırılmış ya da "Uzat"ta bütün ekran.
        private func target(of picture: CGSize, on screen: CGSize) -> CGRect {
            let shown = item?.presentationSize ?? .zero
            let shape = shown.width > 0 && shown.height > 0 ? shown : picture
            if let ratio, ratio == .stretch || (ratio == .fit && ratio.scale(video: shape, screen: screen) != CGSize(width: 1, height: 1)) {
                return CGRect(origin: .zero, size: screen)
            }
            return AVMakeRect(aspectRatio: shape, insideRect: CGRect(origin: .zero, size: screen))
        }
    }
}
