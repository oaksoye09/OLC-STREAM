import AVFoundation

extension AVPlayerItem {
    /// iPhone'un oynatıcısı tam ekranda bu adı gösterir.
    func setTitle(_ title: String) {
        let entry = AVMutableMetadataItem()
        entry.identifier = .commonIdentifierTitle
        entry.value = title as NSString
        entry.extendedLanguageTag = "und"
        externalMetadata = [entry]
    }
}
