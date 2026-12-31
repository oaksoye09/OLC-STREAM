import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import MetalKit
import StreamCore
import SwiftUI
import VideoToolbox

/// Görüntü iyileştirme: kareler büyütülür, araya kare eklenir (`PictureBooster`, iOS 26), keskinleştirilir, renkleri biraz canlandırılır.
enum PictureEnhancement {
    static let storageKey = "goruntuIyilestirme"
    /// Canlı TV'nin kendi anahtarı. Hiç dokunulmadıysa eski ortak ayar geçerlidir.
    static let liveKey = "canliIyilestirme"
    static var isOnInLiveAtFirst: Bool { UserDefaults.standard.bool(forKey: storageKey) }
    static var isOnInLive: Bool { UserDefaults.standard.object(forKey: liveKey) as? Bool ?? isOnInLiveAtFirst }
    static let name = "OLC Enhance"

    /// Neyi değiştirdiği. İyileştiremeyen yayında `nil` olur.
    @MainActor
    static func effect(in embedded: (any EmbeddedPlayback)?) -> String? {
        guard let embedded else { return "Renk ve netlik" }
        return !embedded.canEnhance ? nil : embedded.sharpens ? "Renk ve netlik" : "Renk"
    }
}

/// Canlı TV'de neyin öne alınacağı.
enum EnhancementMode: String, CaseIterable, Identifiable {
    case automatic
    case sport
    case cinema

    static let storageKey = "canliIyilestirmeModu"

    var id: Self { self }

    var name: String {
        switch self {
        case .automatic: "Otomatik (Önerilen)"
        case .sport: "Canlı / Spor"
        case .cinema: "Sinema"
        }
    }

    /// Sinemada filmin kendi 24 karelik akışı korunur.
    var addsFrames: Bool { self != .cinema }
    var sharpness: Float { [.automatic: 0.6, .sport: 0.75, .cinema: 0.4][self] ?? 0.6 }
    var vibrance: Float { [.automatic: 0.25, .sport: 0.35, .cinema: 0.1][self] ?? 0.25 }
    var contrast: Float { self == .cinema ? 1.02 : 1.04 }
    var saturation: Float { self == .cinema ? 1 : 1.04 }
}

/// Canlı TV'de netlik ve rengin ne kadar değişeceği.
enum EnhancementStrength: String, CaseIterable, Identifiable {
    case light
    case clear
    case strong
    case maximum

    static let storageKey = "canliIyilestirmeGucu"

    var id: Self { self }

    var name: String {
        switch self {
        case .light: "Hafif"
        case .clear: "Belirgin"
        case .strong: "Güçlü"
        case .maximum: "Maksimum"
        }
    }

    var factor: Float {
        switch self {
        case .light: 0.5
        case .clear: 1
        case .strong: 1.6
        case .maximum: 2.2
        }
    }
}

/// Üç mod ve kapalı, tek listede. Açıkken altında gücü de seçilir.
struct EnhancementPicker: View {
    @AppStorage(PictureEnhancement.liveKey) private var isOn = PictureEnhancement.isOnInLiveAtFirst
    @AppStorage(EnhancementMode.storageKey) private var mode = EnhancementMode.automatic
    @AppStorage(EnhancementStrength.storageKey) private var strength = EnhancementStrength.clear

    var body: some View {
        Picker("\(PictureEnhancement.name) (Canlı TV)", selection: Binding(get: { isOn ? mode : nil }, set: { choose($0) })) {
            ForEach(EnhancementMode.allCases) { Text($0.name).tag(Optional($0)) }
            Text("Kapalı").tag(EnhancementMode?.none)
        }
        if isOn {
            Picker("\(PictureEnhancement.name) gücü", selection: $strength) {
                ForEach(EnhancementStrength.allCases) { Text($0.name).tag($0) }
            }
        }
    }

    private func choose(_ next: EnhancementMode?) {
        isOn = next != nil
        if let next { mode = next }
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
            FloatNotice.shared.show(isOn ? "\(PictureEnhancement.name): \(effect)" : "\(PictureEnhancement.name) kapandı", symbol: "sparkles", seconds: 2)
        } label: {
            if showsName {
                Label(PictureEnhancement.name, systemImage: "sparkles")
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

/// iPhone'un oynatıcısının ya da KSPlayer'ın görüntüsünü alıp iyileştirilmiş halini tam üstüne çizer.
/// Kare gelmezse (HDR, televizyona gönderme) gizli kalır, alttaki asıl görüntü görünür.
struct EnhancedVideo: UIViewRepresentable {
    let player: AVPlayer?
    /// Kareleri okunabilen gömülü oynatıcı. Verilirse `player` kullanılmaz.
    var embedded: (any EmbeddedPlayback)?
    /// Verilmezse görüntü esnetilmez, oranı dıştaki `PictureFrame` değiştirir.
    var ratio: PictureRatio?
    var mode = EnhancementMode.automatic
    var strength = EnhancementStrength.clear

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
        context.coordinator.change(mode)
        context.coordinator.change(strength)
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
        private var mode = EnhancementMode.automatic
        private var strength = EnhancementStrength.clear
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
        private var tuneBooster: ((EnhancementMode) -> Void)?
        /// Kareler bu kadar önceden alınır ki işlenirken ses görüntüden öne geçmesin.
        private static let lead = 0.12
        private var needsDrawing = false

        init(player: AVPlayer?, boosts: Bool = true) {
            self.player = player
            queue = device?.makeCommandQueue()
            context = queue.map { CIContext(mtlCommandQueue: $0, options: [.cacheIntermediates: false]) }
            super.init()
            if player != nil, boosts { startBooster() }
        }

        private func startBooster() {
            #if !targetEnvironment(simulator)
            guard #available(iOS 26.0, *), PictureBooster.isSupported else { return }
            let booster = PictureBooster { [weak self] pictures in
                DispatchQueue.main.async { [weak self] in self?.receive(pictures) }
            } report: { label in
                DispatchQueue.main.async { BoostStatus.shared.label = label }
            }
            submit = { booster.submit($0) }
            resetBooster = { booster.reset() }
            tuneBooster = { booster.tune(addsFrames: $0.addsFrames, favoursMotion: $0 == .sport) }
            #endif
        }

        private func receive(_ pictures: [TimedPicture]) {
            guard item != nil else { return }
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
            self.embedded = embedded
            original = nil
            frame = nil
        }

        func change(_ strength: EnhancementStrength) {
            guard strength != self.strength else { return }
            self.strength = strength
            needsDrawing = true
        }

        func change(_ mode: EnhancementMode) {
            guard mode != self.mode else { return }
            self.mode = mode
            tuneBooster?(mode)
            needsDrawing = true
        }

        func detach() {
            if let output { item?.remove(output) }
            output = nil
            item = nil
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
            let wanted = submit == nil ? time : output.itemTime(forHostTime: CACurrentMediaTime() + Self.lead)
            var shown = CMTime.invalid
            if output.hasNewPixelBuffer(forItemTime: wanted),
                let next = output.copyPixelBuffer(forItemTime: wanted, itemTimeForDisplay: &shown)
            {
                if let submit, shown.isNumeric, !Self.isHDR(next) {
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
                return hide(view)
            }
            if next !== original {
                original = next
                frame = readable(next)
                needsDrawing = true
            }
            guard let frame else { return hide(view) }
            guard needsDrawing, paint(frame, in: view) else { return }
            needsDrawing = false
            if view.layer.opacity == 0 { view.layer.opacity = 1 }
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
            let sharper = CIFilter.sharpenLuminance()
            sharper.inputImage = bigger.outputImage
            // Büyütülmüş kare zaten nettir, fazlası kenarlarda çizgi bırakır.
            sharper.sharpness = mode.sharpness * strength.factor * (isBoosted ? 0.5 : 1)
            sharper.radius = 2
            let livelier = CIFilter.vibrance()
            livelier.inputImage = sharper.outputImage
            livelier.amount = min(mode.vibrance * strength.factor, 0.8)
            let deeper = CIFilter.colorControls()
            deeper.inputImage = livelier.outputImage
            deeper.contrast = 1 + (mode.contrast - 1) * strength.factor
            deeper.saturation = 1 + (mode.saturation - 1) * strength.factor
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
            let shown = embedded?.videoSize ?? item?.presentationSize ?? .zero
            let shape = shown.width > 0 && shown.height > 0 ? shown : picture
            if let ratio, ratio == .stretch || (ratio == .fit && ratio.scale(video: shape, screen: screen) != CGSize(width: 1, height: 1)) {
                return CGRect(origin: .zero, size: screen)
            }
            return AVMakeRect(aspectRatio: shape, insideRect: CGRect(origin: .zero, size: screen))
        }
    }
}
