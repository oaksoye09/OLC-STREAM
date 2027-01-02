import Foundation
import Observation
import StreamCore

/// Telefondaki videolar: kullanıcının kendi Plex, Jellyfin veya Emby sunucusundan indirdikleri ve Dosyalar'dan ekledikleri.
/// Dosyalar uygulamasında, uygulamanın "Videolar" klasöründe de görünür.
@MainActor
@Observable
final class Downloads: NSObject {
    static let shared = Downloads()

    struct SavedVideo: Identifiable, Hashable {
        var id: URL { url }
        let url: URL
        let size: Int64
        let date: Date
        var title: String { url.deletingPathExtension().lastPathComponent }
    }

    struct Running: Identifiable {
        /// İnecek dosyanın adı.
        let id: String
        var fraction: Double?
        var title: String { (id as NSString).deletingPathExtension }
    }

    private static let types: Set<String> = [
        "mp4", "m4v", "mov", "mkv", "avi", "ts", "m2ts", "webm", "wmv", "flv", "mpg", "mpeg", "3gp",
    ]
    private nonisolated static var folder: URL {
        URL.documentsDirectory.appending(path: "Videolar", directoryHint: .isDirectory)
    }

    private(set) var videos: [SavedVideo] = []
    private(set) var running: [Running] = []
    var failure: String?

    /// Uygulama arka plana geçince de indirme sürer.
    @ObservationIgnored private lazy var session = URLSession(
        configuration: .background(withIdentifier: "com.olcayaksoy01.OlcStream.indirme"), delegate: self,
        delegateQueue: .main)

    /// Yarım kalan indirmelere bağlanır ve klasörü okur.
    func start() {
        reload()
        session.getAllTasks { @Sendable tasks in
            let names = tasks.filter { $0.state == .running }.compactMap(\.taskDescription)
            Task { @MainActor in
                for name in names where !Downloads.shared.running.contains(where: { $0.id == name }) {
                    Downloads.shared.running.append(Running(id: name))
                }
            }
        }
    }

    func reload() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: Self.folder, includingPropertiesForKeys: Array(keys))) ?? []
        videos = files.filter { Self.types.contains($0.pathExtension.lowercased()) }
            .map { file in
                let values = try? file.resourceValues(forKeys: keys)
                return SavedVideo(
                    url: file, size: Int64(values?.fileSize ?? 0), date: values?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.date > $1.date }
    }

    func isSaved(_ title: String) -> Bool { videos.contains { $0.title == Self.fileTitle(title) } }

    func progress(of title: String) -> Running? { running.first { $0.title == Self.fileTitle(title) } }

    func download(_ file: ServerFile, title: String) {
        let name = Self.fileTitle(title) + "." + file.fileExtension
        guard !running.contains(where: { $0.id == name }) else { return }
        if let size = file.size, let free = Self.freeSpace, size + 500_000_000 > free {
            failure = tr("Telefonda yeterli yer yok. Bu video \(size.formatted(.byteCount(style: .file))) yer kaplıyor.")
            return
        }
        var request = URLRequest(url: file.request.url)
        for (field, value) in file.request.headers { request.setValue(value, forHTTPHeaderField: field) }
        let task = session.downloadTask(with: request)
        task.taskDescription = name
        running.append(Running(id: name))
        task.resume()
    }

    func cancel(_ download: Running) {
        running.removeAll { $0.id == download.id }
        let name = download.id
        session.getAllTasks { @Sendable tasks in
            for task in tasks where task.taskDescription == name { task.cancel() }
        }
    }

    func delete(_ video: SavedVideo) {
        try? FileManager.default.removeItem(at: video.url)
        reload()
    }

    /// Dosyalar'dan seçilen videoyu klasöre alır.
    func add(_ file: URL) {
        guard Self.types.contains(file.pathExtension.lowercased()) else {
            failure = tr("Bu dosya bir video değil.")
            return
        }
        do {
            try Self.keep(file, as: file.lastPathComponent)
        } catch {
            failure = tr("Video eklenemedi. Telefonda yer olduğundan emin ol.")
        }
        reload()
    }

    private nonisolated static func keep(_ file: URL, as name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var target = folder.appending(path: name)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        try FileManager.default.moveItem(at: file, to: target)
        // Videolar iPhone'un iCloud yedeğini doldurmasın.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }

    private static func fileTitle(_ title: String) -> String {
        String(title.map { "/:\\".contains($0) ? "-" : $0 }.prefix(100))
    }

    private static var freeSpace: Int64? {
        try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
    }

    private func finish(_ name: String, failure: String?) {
        running.removeAll { $0.id == name }
        if let failure { self.failure = failure }
        reload()
    }
}

extension Downloads: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        guard let name = downloadTask.taskDescription else { return }
        // Geçici dosya bu işlev bitince silinir, bu yüzden hemen taşınır.
        var failure: String?
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        if status == 401 || status == 403 {
            failure = tr("Bu sunucu indirmeye izin vermiyor. Sunucunda hesabına indirme izni verilmiş olmalı.")
        } else if !(200..<300).contains(status) {
            failure = tr("Video indirilemedi. Sunucu dosyayı vermedi.")
        } else {
            do { try Self.keep(location, as: name) } catch { failure = tr("Video kaydedilemedi.") }
        }
        let message = failure
        Task { @MainActor in Downloads.shared.finish(name, failure: message) }
    }

    nonisolated func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard let name = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            let downloads = Downloads.shared
            guard let index = downloads.running.firstIndex(where: { $0.id == name }) else { return }
            // Ekran saniyede onlarca kez yenilenmesin.
            if fraction - (downloads.running[index].fraction ?? -1) >= 0.01 { downloads.running[index].fraction = fraction }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let name = task.taskDescription, let error else { return }
        let isCancelled = (error as? URLError)?.code == .cancelled
        Task { @MainActor in
            Downloads.shared.finish(name, failure: isCancelled ? nil : tr("İndirme yarıda kaldı. Yeniden dene."))
        }
    }
}
