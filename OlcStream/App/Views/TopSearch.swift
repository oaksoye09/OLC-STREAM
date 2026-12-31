import SwiftUI

extension View {
    /// Sekmelerdeki arama alanı. iOS 27 sistemin alanını ekranın altına, kendi alt çubuğumuzun arkasına koyduğu için
    /// alan sayfanın üstünde bizim tarafımızdan çizilir.
    func topSearch(text: Binding<String>, prompt: String, hidesWhenFull: Bool = false) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { UnlessFull(hides: hidesWhenFull) { TopSearchField(text: text, prompt: prompt) } }
    }
}

private struct TopSearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(prompt, text: $text)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !text.isEmpty {
                    Button("Aramayı temizle", systemImage: "xmark.circle.fill") { text = "" }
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
            if isFocused {
                Button("Vazgeç") {
                    text = ""
                    isFocused = false
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .animation(.snappy, value: isFocused)
    }
}
