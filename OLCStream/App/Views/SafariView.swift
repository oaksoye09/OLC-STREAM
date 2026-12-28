import SafariServices
import SwiftUI

struct WebPage: Identifiable {
    var id: URL { url }
    let url: URL
}

/// Resmi web sayfalarını uygulama içinde açan sistem tarayıcısı.
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
