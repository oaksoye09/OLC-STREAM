import OpenGLES
import QuartzCore
import UIKit
import libmpv

/// mpv'nin çizdiği görünüm. Paketteki mpv yalnızca OpenGL ES yüzeyine çizebiliyor.
final class MPVSurface: UIView {
    let painter: MPVPainter

    init(window: FrameScreen) {
        let layer = CAEAGLLayer()
        painter = MPVPainter(layer: layer)
        super.init(frame: .zero)
        backgroundColor = .black
        isUserInteractionEnabled = false
        layer.isOpaque = true
        layer.contentsScale = UITraitCollection.current.displayScale
        // Küçük pencere açıkken mpv'nin katmanı gizlenir ve alttaki kareler görünür.
        window.frame = bounds
        window.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(window)
        self.layer.addSublayer(layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func showsWindow(_ isOn: Bool) {
        painter.layer.isHidden = isOn
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        painter.layer.frame = bounds
        CATransaction.commit()
        painter.resize()
    }
}

/// mpv'nin karelerini katmana çizer. OpenGL'e yalnızca `queue` dokunur.
final class MPVPainter: @unchecked Sendable {
    let layer: CAEAGLLayer
    private let queue = DispatchQueue(label: "mpv-cizim", qos: .userInteractive)
    private let gl = EAGLContext(api: .openGLES3) ?? EAGLContext(api: .openGLES2)
    private var renderer: OpaquePointer?
    private var frame: GLuint = 0
    private var color: GLuint = 0
    private var width: GLint = 0
    private var height: GLint = 0
    private var isActive = true
    private var player: OpaquePointer?
    /// Doluysa kareler ekran yerine küçük pencereye verilir. Orada OpenGL kullanılmaz, arka planda da çalışır.
    private var window: (feed: FrameFeed, width: Int, height: Int)?

    init(layer: CAEAGLLayer) {
        self.layer = layer
    }

    func open(_ player: OpaquePointer) -> Bool {
        queue.sync {
            guard let gl, EAGLContext.setCurrent(gl) else { return false }
            glGenFramebuffers(1, &frame)
            glGenRenderbuffers(1, &color)
            self.player = player
            return connect()
        }
    }

    /// mpv'nin çizerini ekran ya da pencere için kurar.
    private func connect() -> Bool {
        guard let player else { return false }
        if window != nil {
            let result = "sw".withCString { api in
                var parameters = [
                    mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)),
                    mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
                ]
                return mpv_render_context_create(&renderer, player, &parameters)
            }
            return listen(result)
        }
        var functions = mpv_opengl_init_params(
            get_proc_address: { _, name in
                guard let name else { return nil }
                return dlsym(MPVPainter.library, name)
            }, get_proc_address_ctx: nil)
        let result = "opengl".withCString { api in
            withUnsafeMutablePointer(to: &functions) { functions in
                var parameters = [
                    mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)),
                    mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, data: UnsafeMutableRawPointer(functions)),
                    mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
                ]
                return mpv_render_context_create(&renderer, player, &parameters)
            }
        }
        return listen(result)
    }

    private func listen(_ result: CInt) -> Bool {
        guard result >= 0, let renderer else { return false }
        mpv_render_context_set_update_callback(
            renderer,
            { context in
                guard let context else { return }
                Unmanaged<MPVPainter>.fromOpaque(context).takeUnretainedValue().frameReady()
            }, Unmanaged.passUnretained(self).toOpaque())
        return true
    }

    /// Kareleri pencereye çevirir, `nil` ekrana döndürür. mpv bu sırada görüntüyü kapatır,
    /// `done` gelince görüntü parçası yeniden seçilmelidir.
    func send(to feed: FrameFeed?, width: Int, height: Int, done: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            guard player != nil, let gl, EAGLContext.setCurrent(gl) else { return }
            if let renderer {
                mpv_render_context_set_update_callback(renderer, nil, nil)
                mpv_render_context_free(renderer)
            }
            renderer = nil
            window = feed.map { ($0, width, height) }
            _ = connect()
            done()
        }
    }

    /// mpv kapatılmadan önce çağrılır.
    func close() {
        queue.sync {
            guard let gl, EAGLContext.setCurrent(gl) else { return }
            if let renderer {
                mpv_render_context_set_update_callback(renderer, nil, nil)
                mpv_render_context_free(renderer)
            }
            renderer = nil
            player = nil
            glDeleteFramebuffers(1, &frame)
            glDeleteRenderbuffers(1, &color)
            EAGLContext.setCurrent(nil)
        }
    }

    /// iPhone arka plandaki uygulamanın çizmesine izin vermez, çizmeyi sürdüren uygulama kapatılır.
    func setActive(_ value: Bool) {
        queue.sync {
            isActive = value
            guard !value, let gl, EAGLContext.setCurrent(gl) else { return }
            glFinish()
        }
    }

    func resize() {
        queue.async { [self] in
            guard isActive, player != nil, let gl, EAGLContext.setCurrent(gl) else { return }
            glBindFramebuffer(GLenum(GL_FRAMEBUFFER), frame)
            glBindRenderbuffer(GLenum(GL_RENDERBUFFER), color)
            guard gl.renderbufferStorage(Int(GL_RENDERBUFFER), from: layer) else {
                width = 0
                return
            }
            glFramebufferRenderbuffer(GLenum(GL_FRAMEBUFFER), GLenum(GL_COLOR_ATTACHMENT0), GLenum(GL_RENDERBUFFER), color)
            glGetRenderbufferParameteriv(GLenum(GL_RENDERBUFFER), GLenum(GL_RENDERBUFFER_WIDTH), &width)
            glGetRenderbufferParameteriv(GLenum(GL_RENDERBUFFER), GLenum(GL_RENDERBUFFER_HEIGHT), &height)
            draw()
        }
    }

    /// mpv bunu kendi iş parçacığından çağırır, burada mpv'ye dokunulmaz.
    private func frameReady() {
        queue.async { [self] in
            guard let renderer else { return }
            let changes = mpv_render_context_update(renderer)
            if changes & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0 { draw() }
        }
    }

    private func draw() {
        if let window { return draw(in: window) }
        guard isActive, width > 0, height > 0, let renderer, let gl, EAGLContext.setCurrent(gl) else { return }
        var target = mpv_opengl_fbo(fbo: Int32(frame), w: width, h: height, internal_format: 0)
        var isFlipped: CInt = 1
        withUnsafeMutablePointer(to: &target) { target in
            withUnsafeMutablePointer(to: &isFlipped) { isFlipped in
                var parameters = [
                    mpv_render_param(type: MPV_RENDER_PARAM_OPENGL_FBO, data: UnsafeMutableRawPointer(target)),
                    mpv_render_param(type: MPV_RENDER_PARAM_FLIP_Y, data: UnsafeMutableRawPointer(isFlipped)),
                    mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
                ]
                _ = mpv_render_context_render(renderer, &parameters)
            }
        }
        glBindRenderbuffer(GLenum(GL_RENDERBUFFER), color)
        gl.presentRenderbuffer(Int(GL_RENDERBUFFER))
        mpv_render_context_report_swap(renderer)
    }

    private func draw(in window: (feed: FrameFeed, width: Int, height: Int)) {
        guard let renderer else { return }
        window.feed.draw(width: window.width, height: window.height) { address, stride in
            var size = [CInt(window.width), CInt(window.height)]
            var stride = stride
            return "bgr0".withCString { format in
                size.withUnsafeMutableBytes { size in
                    withUnsafeMutablePointer(to: &stride) { stride in
                        var parameters = [
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: size.baseAddress),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: UnsafeMutableRawPointer(mutating: format)),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: UnsafeMutableRawPointer(stride)),
                            mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: address),
                            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
                        ]
                        return mpv_render_context_render(renderer, &parameters) >= 0
                    }
                }
            }
        }
        mpv_render_context_report_swap(renderer)
    }

    private nonisolated(unsafe) static let library = dlopen("/System/Library/Frameworks/OpenGLES.framework/OpenGLES", RTLD_LAZY)
}
