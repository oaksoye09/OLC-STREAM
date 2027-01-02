import StreamCore
import SwiftUI

/// Kitaplık > İndirilenler. İnternet olmadan da oynar.
struct DownloadRows: View {
    private let downloads = Downloads.shared
    @State private var showsPicker = false
    @State private var deleted: Downloads.SavedVideo?

    var body: some View {
        if !downloads.running.isEmpty {
            Section(tr("İniyor")) {
                ForEach(downloads.running) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(item.title).lineLimit(2)
                            Spacer(minLength: 12)
                            Button(tr("Vazgeç"), systemImage: "xmark.circle.fill") { downloads.cancel(item) }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: item.fraction ?? 0)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        if !downloads.videos.isEmpty {
            Section(tr("Telefondaki videolar")) {
                ForEach(downloads.videos) { video in
                    NavigationLink(value: PlayRequest(title: video.title, video: .direct(video.url))) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(video.title).lineLimit(2)
                                Text(video.size.formatted(.byteCount(style: .file)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 12)
                            Button(tr("Sil"), systemImage: "trash") { deleted = video }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(tr("Sil"), systemImage: "trash", role: .destructive) { downloads.delete(video) }
                    }
                }
            }
        }
        Section {
            Button(tr("Dosyalar'dan video ekle"), systemImage: "plus") { showsPicker = true }
                .picksFile(isPresented: $showsPicker) { downloads.add($0) }
                .onAppear { downloads.reload() }
                .alert(
                    tr("Bu video silinsin mi?"),
                    isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }),
                    presenting: deleted
                ) { video in
                    Button(tr("Sil"), role: .destructive) { downloads.delete(video) }
                    Button(tr("Vazgeç"), role: .cancel) {}
                } message: { video in
                    Text(tr("\(video.title) telefondan silinir."))
                }
        } footer: {
            Text(tr("Kendi Plex, Jellyfin veya Emby sunucundaki film ve bölümleri kendi sayfalarından indirebilirsin. Videolar internet olmadan da oynar."))
        }
    }
}

/// Kendi Plex, Jellyfin veya Emby sunucundaki film veya bölümü telefona indirir. Öteki hesaplarda görünmez.
struct DownloadButton: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var episode: Episode?
    private let downloads = Downloads.shared
    @State private var isPreparing = false

    private var title: String {
        guard let episode else { return item.shownName }
        return "\(item.shownName) \(episode.mark.text) \(episode.title)"
    }

    var body: some View {
        if model.canDownload(item) {
            let isSaved = downloads.isSaved(title)
            let isBusy = isPreparing || downloads.progress(of: title) != nil
            Button(
                isSaved ? tr("İndirildi") : isBusy ? tr("İniyor") : tr("İndir"),
                systemImage: isSaved ? "arrow.down.circle.fill" : isBusy ? "arrow.down.circle.dotted" : "arrow.down.circle",
                action: download
            )
            .disabled(isSaved || isBusy)
        }
    }

    private func download() {
        isPreparing = true
        Task {
            do {
                downloads.download(try await model.serverFile(of: item, episode: episode), title: title)
            } catch {
                downloads.failure = error.userMessage
            }
            isPreparing = false
        }
    }
}

extension View {
    /// İndirme hatasını hangi sayfada olunursa olunsun gösterir.
    func showsDownloadFailure() -> some View { modifier(DownloadFailure()) }
}

private struct DownloadFailure: ViewModifier {
    @Bindable private var downloads = Downloads.shared

    func body(content: Content) -> some View {
        content.alert(
            tr("İndirilenler"),
            isPresented: Binding(get: { downloads.failure != nil }, set: { if !$0 { downloads.failure = nil } })
        ) {
        } message: {
            Text(downloads.failure ?? "")
        }
    }
}
