import StreamCore
import CoreMedia
import CoreVideo
import Foundation
import Observation
import VideoToolbox

/// Görünme zamanı belli tek kare.
struct TimedPicture: @unchecked Sendable {
    let buffer: CVPixelBuffer
    let time: CMTime
    var isBoosted = false
}

/// Ara karenin neden bir süreliğine bırakıldığı.
enum BoostPause: Sendable {
    case hot
    case slow

    var text: String {
        switch self {
        case .hot: tr("Telefon ısındı, soğuyunca sürer")
        case .slow: tr("Telefon yetişemedi, yeniden denenecek")
        }
    }
}

/// iPhone'un yapay zekâ çipinin o an yayına ne yaptığı.
@MainActor
@Observable
final class BoostStatus {
    static let shared = BoostStatus()
    private(set) var height: Int?
    private(set) var isSmooth = false
    private(set) var pause: BoostPause?
    /// Karelerin kendi zamanından bulunan hız. iPhone'un anlık ölçüsü 24 ile 27 arasında oynar.
    private(set) var rate: Int?

    func update(height: Int?, isSmooth: Bool, pause: BoostPause?, rate: Int?) {
        if rate != self.rate { self.rate = rate }
        if height != self.height { self.height = height }
        if pause != self.pause { self.pause = pause }
        if isSmooth != self.isSmooth { self.isSmooth = isSmooth }
    }
}

#if !targetEnvironment(simulator)
/// Kareleri Apple'ın VideoToolbox modelleriyle büyütür ve aralarına yeni kare ekler. Her şey telefonda olur.
/// Yetişemezse önce kare eklemeyi, sonra büyütmeyi bırakır; işlenemeyen kare olduğu gibi geri verilir.
@available(iOS 26.0, *)
final class PictureBooster: @unchecked Sendable {
    typealias Delivery = @Sendable ([TimedPicture]) -> Void

    static var isSupported: Bool {
        VTLowLatencySuperResolutionScalerConfiguration.isSupported || VTLowLatencyFrameInterpolationConfiguration.isSupported
    }

    private struct Stage {
        let processor: VTFrameProcessor
        let source: CVPixelBufferPool
        let destination: CVPixelBufferPool
    }

    private let deliver: Delivery
    private let report: @Sendable (_ height: Int?, _ isSmooth: Bool, _ pause: BoostPause?, _ rate: Int?) -> Void
    private let queue = DispatchQueue(label: "goruntu-iyilestirme", qos: .userInteractive)
    private let lock = NSLock()
    private var waiting = 0

    // Aşağıdakilere yalnızca `queue` dokunur.
    private var width = 0
    private var height = 0
    private var scaler: Stage?
    private var scale: Float = 1
    private var smoother: Stage?
    private var previous: TimedPicture?
    private var isSmooth = false
    private var load = 0.0
    /// Modelin ilk kareleri hazırlık yüzünden uzun sürer, yüke sayılmaz.
    private var warmUp = 0
    /// Bırakılan ara kare bu anda yeniden denenir, her seferinde daha uzun beklenir.
    private var pause: BoostPause?
    private var retryAt = 0.0
    private var patience = 15.0
    /// Kareler arasındaki sürelerin toplamı ve sayısı.
    private var rhythm = (seconds: 0.0, count: 0)
    private var rate: Int?
    private var addsFrames = true
    private var enlarges = true
    private var favoursMotion = false
    private var transfer: VTPixelTransferSession?

    init(deliver: @escaping Delivery, report: @escaping @Sendable (_ height: Int?, _ isSmooth: Bool, _ pause: BoostPause?, _ rate: Int?) -> Void) {
        self.deliver = deliver
        self.report = report
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer)
    }

    func submit(_ picture: TimedPicture) {
        lock.lock()
        let isBusy = waiting >= 4
        if !isBusy { waiting += 1 }
        lock.unlock()
        guard !isBusy else { return deliver([picture]) }
        queue.async { [self] in
            handle(picture)
            lock.lock()
            waiting -= 1
            lock.unlock()
        }
    }

    /// `favoursMotion` telefon yetişemeyince büyütmeyi önce bırakır, akıcılık kalır.
    func tune(addsFrames: Bool, enlarges: Bool, favoursMotion: Bool) {
        queue.async { [self] in
            // Renk değişince modeller baştan kurulmaz, akıcılık kesilmez.
            let changes = addsFrames != self.addsFrames || enlarges != self.enlarges
            self.addsFrames = addsFrames
            self.enlarges = enlarges
            self.favoursMotion = favoursMotion
            if changes { close() }
        }
    }

    /// Yayın değişti ya da iyileştirme kapandı.
    func reset() {
        queue.async { [self] in close() }
    }

    private func close() {
        scaler?.processor.endSession()
        smoother?.processor.endSession()
        scaler = nil
        smoother = nil
        previous = nil
        width = 0
        height = 0
        load = 0
        isSmooth = false
        pause = nil
        patience = 15
        rhythm = (0, 0)
        rate = nil
        report(nil, false, nil, nil)
    }

    private func handle(_ picture: TimedPicture) {
        let newWidth = CVPixelBufferGetWidth(picture.buffer)
        let newHeight = CVPixelBufferGetHeight(picture.buffer)
        if newWidth != width || newHeight != height {
            close()
            width = newWidth
            height = newHeight
            openScaler()
            openSmoother()
            tell()
        }
        resumeSmoother()
        guard scaler != nil || smoother != nil else { return deliver([picture]) }

        let started = CACurrentTime.now
        let gap = previous.map { (picture.time - $0.time).seconds } ?? 0
        measure(gap)
        var results: [TimedPicture] = []
        // Yalnızca 24 ile 30 karelik yayın iki katına çıkar, 50 karelik zaten akıcıdır.
        if let smoother, let input = copy(picture.buffer, into: smoother.source) {
            if let previous, gap > 0.030, gap < 0.045, let middle = between(previous.buffer, input, on: smoother) {
                CVBufferPropagateAttachments(picture.buffer, middle)
                let time = previous.time + CMTime(seconds: gap / 2, preferredTimescale: 90_000)
                results.append(enlarged(middle, at: time))
                markSmooth(true)
            } else if gap > 0, gap <= 0.030 {
                markSmooth(false)
            }
            previous = TimedPicture(buffer: input, time: picture.time)
        } else {
            previous = picture
        }
        results.append(enlarged(picture.buffer, at: picture.time))
        deliver(results)
        watch(CACurrentTime.now - started, gap: gap)
    }

    // MARK: - Modeller

    /// 25 karede bir ortalama alınır, atlanan kareler sayılmaz.
    private func measure(_ gap: Double) {
        guard gap > 0.015, gap < 0.045 else { return }
        rhythm = (rhythm.seconds + gap, rhythm.count + 1)
        guard rhythm.count == 25 else { return }
        let measured = Int((25 / rhythm.seconds).rounded())
        rhythm = (0, 0)
        guard measured != rate else { return }
        rate = measured
        tell()
    }

    private func resumeSmoother() {
        guard pause != nil, smoother == nil, addsFrames, CACurrentTime.now >= retryAt else { return }
        guard !Self.isHot else { return retryAt = CACurrentTime.now + 10 }
        pause = nil
        load = 0
        previous = nil
        openSmoother()
        tell()
    }

    private func openScaler() {
        // 1080p ve üstü zaten ekranın çözünürlüğüne yakındır.
        guard enlarges, height < 1000, VTLowLatencySuperResolutionScalerConfiguration.isSupported else { return }
        let factors = VTLowLatencySuperResolutionScalerConfiguration.supportedScaleFactors(frameWidth: width, frameHeight: height)
        guard let factor = factors.filter({ $0 > 1 }).min() else { return }
        let configuration = VTLowLatencySuperResolutionScalerConfiguration(
            frameWidth: width, frameHeight: height, scaleFactor: factor)
        scale = factor
        scaler = stage(
            configuration, source: configuration.sourcePixelBufferAttributes, destination: configuration.destinationPixelBufferAttributes,
            bigger: factor)
        warmUp = 12
    }

    private func openSmoother() {
        guard addsFrames, VTLowLatencyFrameInterpolationConfiguration.isSupported,
            let configuration = VTLowLatencyFrameInterpolationConfiguration(
                frameWidth: width, frameHeight: height, numberOfInterpolatedFrames: 1)
        else { return }
        smoother = stage(
            configuration, source: configuration.sourcePixelBufferAttributes, destination: configuration.destinationPixelBufferAttributes,
            bigger: 1)
        warmUp = 12
    }

    private func stage(
        _ configuration: any VTFrameProcessorConfiguration, source: [String: any Sendable], destination: [String: any Sendable],
        bigger factor: Float
    ) -> Stage? {
        let processor = VTFrameProcessor()
        guard let input = pool(source, width: width, height: height),
            let output = pool(destination, width: Int(Float(width) * factor), height: Int(Float(height) * factor))
        else { return nil }
        do {
            try processor.startSession(configuration: configuration)
        } catch {
            return nil
        }
        return Stage(processor: processor, source: input, destination: output)
    }

    private func pool(_ wanted: [String: any Sendable], width: Int, height: Int) -> CVPixelBufferPool? {
        var attributes: [String: Any] = wanted
        if let formats = attributes[kCVPixelBufferPixelFormatTypeKey as String] as? [Any] {
            attributes[kCVPixelBufferPixelFormatTypeKey as String] = formats.first
        }
        if attributes[kCVPixelBufferPixelFormatTypeKey as String] == nil {
            attributes[kCVPixelBufferPixelFormatTypeKey as String] = Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        }
        attributes[kCVPixelBufferWidthKey as String] = width
        attributes[kCVPixelBufferHeightKey as String] = height
        attributes[kCVPixelBufferMetalCompatibilityKey as String] = true
        if attributes[kCVPixelBufferIOSurfacePropertiesKey as String] == nil {
            attributes[kCVPixelBufferIOSurfacePropertiesKey as String] = [String: Any]()
        }
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        return pool
    }

    private func buffer(from pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return buffer
    }

    /// Modelin istediği biçimde kopya. Renk bilgisi aynen taşınır.
    private func copy(_ picture: CVPixelBuffer, into pool: CVPixelBufferPool) -> CVPixelBuffer? {
        guard let transfer, let copy = buffer(from: pool) else { return nil }
        CVBufferPropagateAttachments(picture, copy)
        return VTPixelTransferSessionTransferImage(transfer, from: picture, to: copy) == noErr ? copy : nil
    }

    // MARK: - Tek kare

    private func between(_ first: CVPixelBuffer, _ second: CVPixelBuffer, on stage: Stage) -> CVPixelBuffer? {
        guard let output = buffer(from: stage.destination),
            let before = VTFrameProcessorFrame(buffer: first, presentationTimeStamp: CMTime(value: 0, timescale: 50)),
            let after = VTFrameProcessorFrame(buffer: second, presentationTimeStamp: CMTime(value: 2, timescale: 50)),
            let middle = VTFrameProcessorFrame(buffer: output, presentationTimeStamp: CMTime(value: 1, timescale: 50)),
            let parameters = VTLowLatencyFrameInterpolationParameters(
                sourceFrame: after, previousFrame: before, interpolationPhase: [0.5], destinationFrames: [middle])
        else { return nil }
        guard run(parameters, on: stage.processor) else {
            smoother?.processor.endSession()
            smoother = nil
            markSmooth(false)
            return nil
        }
        return output
    }

    private func enlarged(_ picture: CVPixelBuffer, at time: CMTime) -> TimedPicture {
        let plain = TimedPicture(buffer: picture, time: time, isBoosted: false)
        guard let scaler, let input = copy(picture, into: scaler.source), let output = buffer(from: scaler.destination),
            let source = VTFrameProcessorFrame(buffer: input, presentationTimeStamp: time),
            let target = VTFrameProcessorFrame(buffer: output, presentationTimeStamp: time)
        else { return plain }
        guard run(VTLowLatencySuperResolutionScalerParameters(sourceFrame: source, destinationFrame: target), on: scaler.processor) else {
            scaler.processor.endSession()
            self.scaler = nil
            tell()
            return plain
        }
        CVBufferPropagateAttachments(picture, output)
        return TimedPicture(buffer: output, time: time, isBoosted: true)
    }

    private final class Outcome: @unchecked Sendable {
        var isDone = false
    }

    private func run(_ parameters: any VTFrameProcessorParameters, on processor: VTFrameProcessor) -> Bool {
        let outcome = Outcome()
        let finished = DispatchSemaphore(value: 0)
        processor.process(parameters: parameters) { _, error in
            outcome.isDone = error == nil
            finished.signal()
        }
        return finished.wait(timeout: .now() + 1) == .success && outcome.isDone
    }

    // MARK: - Hız

    private static var isHot: Bool {
        ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    }

    /// Bir karenin işi, sonraki kare gelene kadar bitmelidir. Telefon ısınınca da yük azaltılır.
    private func watch(_ spent: Double, gap: Double) {
        guard gap > 0.01, gap < 0.1 else { return }
        if warmUp > 0 { warmUp -= 1 } else { load = load * 0.95 + min(spent / gap, 3) * 0.05 }
        let isHot = Self.isHot
        guard load > 0.85 || isHot else { return }
        load = 0
        if favoursMotion, isSmooth, scaler != nil {
            scaler?.processor.endSession()
            scaler = nil
            tell()
        } else if smoother != nil, isSmooth || scaler == nil {
            smoother?.processor.endSession()
            smoother = nil
            isSmooth = false
            pause = isHot ? .hot : .slow
            retryAt = CACurrentTime.now + patience
            patience = min(patience * 2, 120)
            tell()
        } else if !isHot, scaler != nil {
            scaler?.processor.endSession()
            scaler = nil
            tell()
        }
    }

    private func markSmooth(_ value: Bool) {
        guard value != isSmooth else { return }
        isSmooth = value
        tell()
    }

    private func tell() {
        report(scaler == nil ? nil : Int(Float(height) * scale), isSmooth, pause, rate)
    }
}

private enum CACurrentTime {
    static var now: Double { ProcessInfo.processInfo.systemUptime }
}
#endif
