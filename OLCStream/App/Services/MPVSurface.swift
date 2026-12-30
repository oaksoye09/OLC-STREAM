import OpenGLES
import QuartzCore
import UIKit
import libmpv

/// mpv'nin çizdiği görünüm. Paketteki mpv yalnızca OpenGL ES yüzeyine çizebiliyor.
final class MPVSurface: UIView {
    let painter: MPVPainter

    init() {
        let layer = CAEAGLLayer()
        painter = MPVPainter(layer: layer)
        super.init(frame: .zero)
        backgroundColor = .black
        isUserInteractionEnabled = false
        layer.isOpaque = true
        layer.contentsScale = UITraitCollection.current.displayScale
        self.layer.addSublayer(layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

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

    init(layer: CAEAGLLayer) {
        self.layer = layer
    }

    func open(_ player: OpaquePointer) -> Bool {
        queue.sync {
            guard let gl, EAGLContext.setCurrent(gl) else { return false }
            glGenFramebuffers(1, &frame)
            glGenRenderbuffers(1, &color)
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
            guard result >= 0, let renderer else { return false }
            mpv_render_context_set_update_callback(
                renderer,
                { context in
                    guard let context else { return }
                    Unmanaged<MPVPainter>.fromOpaque(context).takeUnretainedValue().frameReady()
                }, Unmanaged.passUnretained(self).toOpaque())
            return true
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
            guard isActive, let gl, EAGLContext.setCurrent(gl) else { return }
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

    private nonisolated(unsafe) static let library = dlopen("/System/Library/Frameworks/OpenGLES.framework/OpenGLES", RTLD_LAZY)
}
