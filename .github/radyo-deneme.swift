import AVFoundation
// Radyo ilk dokunuşta neden durur: uygulamadaki sırayla açar, durum değişimlerini yazar.
setvbuf(stdout, nil, _IONBF, 0)
let S = [
    ("90lar", "http://37.247.98.8/stream/166/"), ("superfm", "http://29043.live.streamtheworld.com/SUPER_FMAAC_SC"),
    ("best-hls", "https://ssldyg.radyotvonline.com/best/bestfm.stream/playlist.m3u8"),
    ("joy-redir", "https://playerservices.streamtheworld.com/api/livestream-redirect/JOY_TURK.mp3"),
    ("trtfm", "https://trt.radyotvonline.net/trtfm"), ("trtturku-hls", "https://rd-trtturku.medya.trt.com.tr/master_128.m3u8"),
    ("fenomen", "https://live.radyofenomen.com/fenomen/128/icecast.audio"), ("radyo7", "http://46.20.3.250/;stream"),
    ("babaradyo", "http://officialbabaradyo.radyotvonline.net/babaofficial"), ("kafa-hls", "https://moondigitalmaster.radyotvonline.net/kafaradyo/playlist.m3u8"),
]
let player = AVPlayer()
var start = Date()
func log(_ s: String) { print(String(format: "  %6.2f %@", Date().timeIntervalSince(start), s)) }
func name(_ s: AVPlayer.TimeControlStatus) -> String { s == .playing ? "PLAYING" : s == .paused ? "PAUSED" : "waiting(\(player.reasonForWaitingToPlay?.rawValue.suffix(24) ?? "-"))" }
let o = player.observe(\.timeControlStatus) { p, _ in
    let at = name(p.timeControlStatus)
    Task { @MainActor in log("kvo \(at) / okununca \(name(player.timeControlStatus)) rate=\(player.rate) item=\(player.currentItem?.status.rawValue ?? -1)") }
}
var so: NSKeyValueObservation?
@MainActor func open(_ s: (String, String), _ seconds: Double) async {
    start = Date(); print("== \(s.0)")
    let item = AVPlayerItem(url: URL(string: s.1)!)
    so = item.observe(\.status) { i, _ in
        let e = i.error as NSError?; let u = e?.userInfo[NSUnderlyingErrorKey] as? NSError
        Task { @MainActor in log("item \(i.status.rawValue) \(e.map { "\($0.domain) \($0.code) alt=\(u?.code ?? 0)" } ?? "")") }
    }
    player.replaceCurrentItem(with: item); player.play()
    log("play() sonrasi \(name(player.timeControlStatus)) rate=\(player.rate)")
    try? await Task.sleep(for: .seconds(seconds))
    log("SON \(name(player.timeControlStatus)) t=\(player.currentTime().seconds)")
}
Task { @MainActor in
    for n in ["AVPlayerItemPlaybackStalledNotification", "AVPlayerItemFailedToPlayToEndTimeNotification", "AVPlayerItemDidPlayToEndTimeNotification"] {
        NotificationCenter.default.addObserver(forName: .init(n), object: nil, queue: .main) { x in
            let e = (x.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError).map { "\($0.code)" } ?? ""
            MainActor.assumeIsolated { log("BILDIRIM \(n) \(e)") } }
    }
    print("### calarken degistirme"); for s in S { await open(s, 7) }
    print("### acilirken degistirme (1 sn)"); for s in S { await open(s, 1) }
    print("### durdurup acma"); for s in S.prefix(5) { player.replaceCurrentItem(with: nil); try? await Task.sleep(for: .seconds(1)); await open(s, 6) }
    exit(0)
}
RunLoop.main.run()
