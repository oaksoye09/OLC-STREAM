import StreamCore
import SwiftUI

/// Uygulamanın dilini açılışta ve ayardan değişince uygular.
enum LanguageChoice {
    private static let systemKey = "AppleLanguages"

    static func start() {
        apply(AppLanguage(rawValue: UserDefaults.standard.string(forKey: AppLanguage.key) ?? "") ?? .system)
    }

    /// Tarih seçici gibi telefonun kendi parçaları seçilen dile uygulama yeniden açılınca geçer.
    static func choose(_ language: AppLanguage) {
        if language == .system {
            UserDefaults.standard.removeObject(forKey: systemKey)
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: systemKey)
        }
        apply(language)
    }

    private static func apply(_ language: AppLanguage) {
        AppLanguage.use(language, folder: Bundle.main.resourceURL, phoneLanguages: phoneLanguages)
    }

    /// Uygulama için seçilen dil karışmasın diye telefonun genel ayarından okunur.
    private static var phoneLanguages: [String] {
        let phone = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        return phone?[systemKey] as? [String] ?? Locale.preferredLanguages
    }
}

/// Arapça sağdan sola dizilir, tarih ve sayılar seçili dilde yazılır.
struct LanguageSpace: ViewModifier {
    let language: AppLanguage

    func body(content: Content) -> some View {
        // Seçim değişince yeniden okunur.
        let current = language == .system ? AppLanguage.current : language
        content
            .environment(\.locale, AppLanguage.locale)
            .environment(\.layoutDirection, current.isRightToLeft ? .rightToLeft : .leftToRight)
    }
}

/// Dil değişince sayfaları baştan kurar, açık sayfada eski dilden yazı kalmaz.
struct LanguageRefresh: ViewModifier {
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system

    func body(content: Content) -> some View { content.id(language) }
}

/// Ayarlar > Dil.
struct LanguageView: View {
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system

    var body: some View {
        List {
            Section {
                ForEach(AppLanguage.allCases) { choice in
                    Button {
                        LanguageChoice.choose(choice)
                        language = choice
                    } label: {
                        HStack {
                            Text(choice.name).foregroundStyle(Color.primary)
                            Spacer()
                            if choice == language { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(choice == language ? .isSelected : [])
                }
            } footer: {
                Text(tr("Seçince uygulama o dile geçer ve ana sayfaya döner. Bazı yazılar uygulamayı kapatıp açınca değişir. Kanal, film ve kategori adları hesabından geldiği gibi kalır. Widget'lar telefonun dilini kullanır."))
            }
        }
        .navigationTitle(tr("Dil"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
