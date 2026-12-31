import SwiftUI

/// Film bilgisinin kaynağı.
struct TitleSettingsView: View {
    @AppStorage(AppModel.tmdbKey) private var savedKey = ""
    @State private var key = ""

    var body: some View {
        Form {
            Section {
                SecureField("TMDB anahtarı", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Kaydet") { savedKey = key.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .disabled(key == savedKey)
                if !savedKey.isEmpty {
                    Button("Anahtarı sil", role: .destructive) {
                        savedKey = ""
                        key = ""
                    }
                }
            } footer: {
                Text("İsteğe bağlı. Anahtar eklersen afişler ve adlar Türkçe olur, eklenti açıkken ana sayfaya yerli yapımlar ile zombi, mafya, uzay gibi konular gelir. Anahtar yalnızca TMDB'ye gönderilir.")
            }
            Section {
                Link("TMDB'de ücretsiz anahtar al", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
            }
        }
        .navigationTitle("Film bilgisi")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { key = savedKey }
    }
}
