import StreamCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

extension View {
    /// Dosyalar penceresini açar. Dosyanın kopyası alınır: Feather gibi araçlarla imzalanan uygulamada
    /// dosyanın kendisini açmaya iPhone izin vermeyebilir, kopyası her zaman okunur.
    func picksFile(isPresented: Binding<Bool>, completion: @escaping @MainActor (URL) -> Void) -> some View {
        sheet(isPresented: isPresented) {
            FilePicker { file in
                isPresented.wrappedValue = false
                if let file { completion(file) }
            }
            .ignoresSafeArea()
        }
    }
}

private struct FilePicker: UIViewControllerRepresentable {
    let finish: @MainActor (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Tür sınırı konmaz, yoksa iPhone'un tanımadığı dosyalar gri kalır. İçerik açılırken denetlenir.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let finish: @MainActor (URL?) -> Void

        init(finish: @escaping @MainActor (URL?) -> Void) {
            self.finish = finish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }
    }
}

/// Seçilemeyen yedek için ikinci yol: Dosyalar'da uygulamanın kendi klasörüne konan yedekler.
enum BackupFolder {
    static let fileExtension = "olcyedek"

    /// En yenisi başta. "Inbox", Paylaş ile gönderilen dosyaların geldiği yerdir.
    static func files() -> [URL] {
        let folder = URL.documentsDirectory
        // Klasör boşken Dosyalar uygulamada görünmez.
        let note = folder.appending(path: "Yedeğini buraya koy.txt")
        if !FileManager.default.fileExists(atPath: note.path) {
            try? Data(tr("Yedek dosyanı bu klasöre taşı, sonra uygulamada Ayarlar > Yedek sayfasını aç.").utf8).write(to: note)
        }
        return [folder, folder.appending(path: "Inbox")]
            .flatMap {
                (try? FileManager.default.contentsOfDirectory(
                    at: $0, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            }
            .filter { $0.pathExtension.lowercased() == fileExtension }
            .sorted { date(of: $0) > date(of: $1) }
    }

    static func read(_ file: URL) -> Data? {
        let hasAccess = file.startAccessingSecurityScopedResource()
        defer { if hasAccess { file.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: file)
    }

    private static func date(of file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}

/// Dosyalar'da yedeğe dokununca veya Paylaş'tan uygulama seçilince geri yükleme sayfasını açar.
struct OpenedBackup: ViewModifier {
    private struct Opened: Identifiable {
        let id = UUID()
        let data: Data
    }

    @State private var opened: Opened?
    @State private var isUnreadable = false

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                guard url.isFileURL else { return }
                if let data = BackupFolder.read(url) { opened = Opened(data: data) } else { isUnreadable = true }
            }
            .sheet(item: $opened) { backup in
                NavigationStack {
                    BackupView(imported: backup.data)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(tr("Kapat"), systemImage: "xmark") { opened = nil }
                            }
                        }
                }
            }
            .alert(tr("Dosya okunamadı"), isPresented: $isUnreadable) {}
    }
}
