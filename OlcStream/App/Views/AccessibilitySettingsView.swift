import SwiftUI
import UIKit

/// Ayarlar > Erişilebilirlik.
struct AccessibilitySettingsView: View {
    @AppStorage(SpokenControls.storageKey) private var keepsControls = true
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpeaking

    var body: some View {
        List {
            Section {
                LabeledContent("VoiceOver", value: isSpeaking ? "Açık" : "Kapalı")
                Toggle("VoiceOver'da oynatıcı düğmelerini hep göster", isOn: $keepsControls)
            } footer: {
                Text("VoiceOver'ı iPhone'un Ayarlar > Erişilebilirlik bölümünden açıp kapatabilirsin. Bu seçenek açıkken oynatıcının düğmeleri kendiliğinden gizlenmez.")
            }
        }
        .navigationTitle("Erişilebilirlik")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Ekran okunurken düğmeler kaybolursa bulunamaz.
@MainActor
enum SpokenControls {
    nonisolated static let storageKey = "voiceOverDugmeleri"

    static var stay: Bool {
        UIAccessibility.isVoiceOverRunning && (UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true)
    }
}
