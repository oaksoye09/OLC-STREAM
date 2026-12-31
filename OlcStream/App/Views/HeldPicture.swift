import SwiftUI

/// Kanal değişirken önceki kanalın son görüntüsü. Yenisi gelene kadar ekran kararmaz.
struct HeldPicture: Identifiable {
    let id = UUID()
    let view: UIView
    /// Seçilen görüntü oranı aynı kalsın diye yayının boyu.
    let videoSize: CGSize

    /// Görüntünün o anki halini alır. Alınamazsa `nil` döner, ekran eskisi gibi kararır.
    @MainActor
    init?(of screen: UIView?, videoSize: CGSize) {
        guard let screen, screen.window != nil, !screen.bounds.isEmpty,
            let copy = screen.snapshotView(afterScreenUpdates: false)
        else { return nil }
        copy.isUserInteractionEnabled = false
        view = copy
        self.videoSize = videoSize
    }
}

struct HeldPictureView: UIViewRepresentable {
    let picture: HeldPicture

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.isUserInteractionEnabled = false
        picture.view.frame = container.bounds
        picture.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(picture.view)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {}
}
