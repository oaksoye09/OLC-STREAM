import StreamCore
import SwiftUI

extension View {
    /// Sekmelerdeki arama alanı. iOS 27 sistemin alanını ekranın altına, kendi alt çubuğumuzun arkasına koyduğu için
    /// alan sayfanın üstünde bizim tarafımızdan çizilir.
    /// `isOpened` verilirse alan yalnızca açılınca görünür, vazgeçince yeniden gizlenir.
    func topSearch(text: Binding<String>, prompt: String, hidesWhenFull: Bool = false, isOpened: Binding<Bool>? = nil) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            if isOpened?.wrappedValue != false || !text.wrappedValue.isEmpty {
                UnlessFull(hides: hidesWhenFull) { TopSearchField(text: text, prompt: prompt, isOpened: isOpened) }
            }
        }
    }
}

private struct TopSearchField: View {
    @Binding var text: String
    let prompt: String
    let isOpened: Binding<Bool>?
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var scheme

    private var ink: Color { scheme == .dark ? .white : .black }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                // Alan sistemin temasına göre boyanır, seçilen tasarım ondan farklıysa beyaz zeminde beyaz yazı kalıyordu.
                TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(ink.opacity(0.6)))
                    .foregroundStyle(ink)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !text.isEmpty {
                    Button(tr("Aramayı temizle"), systemImage: "xmark.circle.fill") { text = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .glass(in: .capsule)
            .contentShape(.capsule)
            .onTapGesture { isFocused = true }
            if isFocused || isOpened != nil {
                Button(tr("Vazgeç")) {
                    text = ""
                    isFocused = false
                    isOpened?.wrappedValue = false
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .animation(.snappy, value: isFocused)
        .onAppear { if isOpened != nil { isFocused = true } }
    }
}
