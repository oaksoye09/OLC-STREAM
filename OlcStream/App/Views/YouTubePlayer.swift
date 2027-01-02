import StreamCore
import AVFoundation
import SwiftUI
import WebKit

/// YouTube'un kendi gömülü oynatıcısı. Reklamlara ve denetimlere dokunulmaz.
struct YouTubePlayer: UIViewRepresentable {
    let video: WebVideo
    var isMuted = false
    var showsControls = true
    /// Videonun başlayacağı saniye.
    var startsAt = 0
    let onFailure: () -> Void
    /// Oynatıcıdaki YouTube bağlantılarına dokununca çağrılır.
    let openPage: (URL) -> Void
    /// Video sonuna gelince çağrılır.
    var onEnd: () -> Void = {}
    /// Görüntü gerçekten başlayınca çağrılır.
    var onPlaying: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(onFailure: onFailure, openPage: openPage, onEnd: onEnd, onPlaying: onPlaying) }

    func makeUIView(context: Context) -> WKWebView {
        // Sessiz moddayken de ses gelsin.
        if !isMuted { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback) }

        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.userContentController.add(context.coordinator, name: Coordinator.messageName)

        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.isScrollEnabled = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        context.coordinator.video = video
        context.coordinator.isMuted = isMuted
        view.loadHTMLString(Self.page.replacing("MUTED", with: isMuted ? "1" : "0").replacing("CONTROLS", with: showsControls ? "1" : "0").replacing("STARTS", with: startsAt > 0 ? "&start=\(startsAt)" : ""), baseURL: Coordinator.origin)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        if context.coordinator.isMuted != isMuted {
            context.coordinator.isMuted = isMuted
            if !isMuted { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback) }
            context.coordinator.applySound(in: view)
        }
        guard context.coordinator.video != video else { return }
        context.coordinator.video = video
        context.coordinator.play(in: view)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: Coordinator.messageName)
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        static let messageName = "olcstream"
        /// YouTube gömülü oynatıcıdan, onu gösteren uygulamanın kimliğini ister.
        static let origin = URL(string: "https://com.olcayaksoy01.olcstream")!

        var video: WebVideo?
        private let onFailure: () -> Void
        private let openPage: (URL) -> Void
        private let onEnd: () -> Void
        private let onPlaying: () -> Void
        var isMuted = false
        private var isLoaded = false

        init(onFailure: @escaping () -> Void, openPage: @escaping (URL) -> Void, onEnd: @escaping () -> Void, onPlaying: @escaping () -> Void) {
            self.onFailure = onFailure
            self.openPage = openPage
            self.onEnd = onEnd
            self.onPlaying = onPlaying
        }

        /// Video yeniden yüklenmeden sesi açılır ya da kapanır.
        func applySound(in view: WKWebView) {
            view.evaluateJavaScript("sound(\(isMuted ? 1 : 0))", completionHandler: nil)
        }

        func play(in view: WKWebView) {
            guard isLoaded, let video else { return }
            view.evaluateJavaScript("play('\(video.id)', '\(video.channel ?? "")')", completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applySound(in: webView)
            play(in: webView)
        }

        func userContentController(
            _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            if let video, message.body as? String == "playing:\(video.id)" { return onPlaying() }
            if let video, message.body as? String == "ended:\(video.id)" { return onEnd() }
            // Önceki videonun gecikmiş hatası yenisine yazılmaz.
            guard message.body as? String == video?.id else { return }
            onFailure()
        }

        /// Oynatıcıdaki YouTube bağlantıları oynatıcının yerine değil, uygulama içi tarayıcıda açılır.
        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            let leavesPlayer = navigationAction.targetFrame == nil || navigationAction.navigationType == .linkActivated
            guard leavesPlayer else { return .allow }
            // Tarayıcı ekranı yalnızca web adreslerini kabul eder.
            if let url = navigationAction.request.url, ["http", "https"].contains(url.scheme?.lowercased()) {
                openPage(url)
            }
            return .cancel
        }
    }

    private static let page = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
        html, body, #box, iframe { margin: 0; width: 100%; height: 100%; border: 0; background: #000; overflow: hidden }
        </style>
        </head>
        <body>
        <div id="box"></div>
        <script>
        var player = null, ready = false, wanted = "", channel = "", muted = MUTED;

        function sound(isMuted) {
            muted = isMuted;
            if (!player || !ready) return;
            if (muted) player.mute(); else player.unMute();
        }

        function play(id, channelID) {
            wanted = id;
            channel = channelID;
            if (player && ready) player.loadVideoById(id);
            else if (window.YT && YT.Player) build("https://www.youtube.com/embed/" + id + "?");
        }

        function build(address) {
            ready = false;
            var started = wanted;
            document.getElementById("box").innerHTML = '<iframe id="p" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe>';
            document.getElementById("p").src = address + "enablejsapi=1&playsinline=1&autoplay=1&mute=" + muted + "&controls=CONTROLS&rel=0STARTS&origin=" + encodeURIComponent(location.origin);
            player = new YT.Player("p", { events: {
                onReady: function (event) {
                    ready = true;
                    sound(muted);
                    if (started !== wanted) event.target.loadVideoById(wanted);
                    else event.target.playVideo();
                },
                onStateChange: function (event) {
                    if (event.data === YT.PlayerState.PLAYING) window.webkit.messageHandlers.olcstream.postMessage("playing:" + wanted);
                    if (event.data === YT.PlayerState.ENDED) {
                        if (channel) useChannel();
                        else window.webkit.messageHandlers.olcstream.postMessage("ended:" + wanted);
                    }
                },
                onError: function () {
                    if (channel) useChannel();
                    else window.webkit.messageHandlers.olcstream.postMessage(wanted);
                }
            } });
        }

        // Canlı yayının adresi değişmiş: kanalın o anki yayını denenir.
        function useChannel() {
            var address = "https://www.youtube.com/embed/live_stream?channel=" + channel + "&";
            channel = "";
            build(address);
        }

        function onYouTubeIframeAPIReady() {
            if (wanted && !player) play(wanted, channel);
        }
        </script>
        <script src="https://www.youtube.com/iframe_api"></script>
        </body>
        </html>
        """
}

/// Üstte video, altta aynı listenin diğer yayınları.
struct WatchView: View {
    @State private var screen = ScreenShape.shared
    let list: WebVideoList
    @State private var video: WebVideo
    @State private var failed = false
    @State private var browser: WebPage?

    init(request: WatchRequest) {
        list = request.list
        _video = State(initialValue: request.video)
    }

    private var isLandscape: Bool { screen.isLandscape }

    var body: some View {
        VStack(spacing: 0) {
            // YouTube kendi oynatıcısının üstüne yazı konmasına izin vermez.
            if !isLandscape { ClockWeatherRow(edge: .top) }
            YouTubePlayer(video: video, showsControls: !list.isLive) {
                // Sahibi gömülü oynatmayı kapatmış: kendi sayfası uygulamanın içinde açılır.
                failed = true
                browser = WebPage(url: video.page)
            } openPage: {
                browser = WebPage(url: $0)
            }
                .overlay { if failed { failure } }
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: isLandscape ? .infinity : nil)
                .background(.black)
            if !isLandscape {
                others
                ClockWeatherRow(edge: .bottom)
            }
        }
        .stopsRadio()
        .measuresScreen()
        .navigationTitle(video.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isLandscape ? .hidden : .automatic, for: .tabBar)
        .fullScreenCover(item: $browser) { page in
            SafariView(url: page.url).ignoresSafeArea()
        }
    }

    private var failure: some View {
        VStack(spacing: 12) {
            Text(tr("Bu yayın yalnızca kendi sayfasında oynuyor."))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Button(tr("Sayfasını aç")) { browser = WebPage(url: video.page) }
                .mainButton()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }

    private var others: some View {
        ScrollViewReader { proxy in
            List(list.videos) { other in
                Button {
                    failed = false
                    video = other
                } label: {
                    HStack(spacing: 12) {
                        WebPicture(url: other.picture)
                            .frame(width: 96)
                            .clipShape(.rect(cornerRadius: 8))
                        Text(other.name)
                        Spacer(minLength: 0)
                        if other == video {
                            Image(systemName: "waveform")
                                .foregroundStyle(.tint)
                                .accessibilityLabel(tr("Şu an açık"))
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .onAppear { proxy.scrollTo(video.id, anchor: .center) }
        }
    }
}
