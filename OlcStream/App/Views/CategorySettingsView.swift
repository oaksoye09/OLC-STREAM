import LocalAuthentication
import StreamCore
import SwiftUI

/// Hesapların kategorilerini gizleme, kilitleme ve sıralama.
struct CategorySettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var kind = MediaKind.live
    @State private var search = ""
    @State private var categoryToLock: MediaCategory?
    @State private var renamed: NameTarget?

    var body: some View {
        Group {
            if model.isLocked {
                LockedCategoriesPrompt()
            } else {
                list
            }
        }
        .navigationTitle(tr("Kategoriler"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        let all = model.allCategories(of: kind).arranged(by: model.order(of: .categories, in: kind), id: \.id)
        let shown = search.isEmpty ? all : all.filter { $0.name.localizedStandardContains(search) }
        let hidden = model.categoryRules.hidden(in: kind)
        let locked = model.categoryRules.locked(in: kind)
        return List {
            Section {
                Picker(tr("Bölüm"), selection: $kind) {
                    ForEach(MediaKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Button(tr("Yabancı ülkeleri gizle"), systemImage: "eye.slash") {
                    model.setHiddenCategories(hidden.union(all.filter(\.isForeign).map(\.id)), in: kind)
                }
                .disabled(!all.contains { $0.isForeign && !hidden.contains($0.id) })
                Button(tr("Yetişkin kategorilerini gizle"), systemImage: "eye.slash") {
                    model.setHiddenCategories(hidden.union(all.filter(\.isAdult).map(\.id)), in: kind)
                }
                .disabled(!all.contains { $0.isAdult && !hidden.contains($0.id) })
                Button(tr("Hepsini göster"), systemImage: "eye") { model.setHiddenCategories([], in: kind) }
                    .disabled(hidden.isEmpty)
            } footer: {
                Text(tr("Göz, kategoriyi her yerden gizler. Kilit, şifre girilene kadar gizler. Kalem, görünen adını değiştirir."))
            }
            Section {
                ForEach(shown) { category in
                    row(category, isHidden: hidden.contains(category.id), isLocked: locked.contains(category.id))
                        .moveDisabled(!search.isEmpty)
                }
                .onMove { from, to in
                    var moved = all
                    moved.move(fromOffsets: from, toOffset: to)
                    model.setOrder(moved.map(\.id), of: .categories, in: kind)
                }
            } header: {
                if !all.isEmpty { Text(tr("\(all.count) kategori, \(hidden.count) gizli")) }
            }
            if model.categoryRules.hasLocks {
                Section {
                    Button(tr("Şimdi kilitle"), systemImage: "lock") { model.lockCategories() }
                    Button(tr("Bütün kilitleri ve şifreyi kaldır"), role: .destructive) { model.removeCategoryLocks() }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .searchable(text: $search, prompt: tr("Kategori ara"))
        .overlay {
            if all.isEmpty, model.isLoading(kind) {
                ProgressView(tr("Kategoriler geliyor"))
            } else if all.isEmpty {
                ContentUnavailableView(tr("Bu bölümde kategori yok"), systemImage: "tray")
            }
        }
        .task(id: kind) { await model.loadIfNeeded(kind) }
        .modifier(NameEditing(target: $renamed))
        .modifier(NewLockCode(category: $categoryToLock) { model.setLocked(true, $0, in: kind) })
    }

    private func row(_ category: MediaCategory, isHidden: Bool, isLocked: Bool) -> some View {
        HStack(spacing: 16) {
            Text(category.shownName).foregroundStyle(isHidden ? Color.secondary : Color.primary)
            Spacer()
            Button(tr("Yeniden adlandır"), systemImage: "pencil") { renamed = .category(category) }.foregroundStyle(.tertiary)
            Button(isLocked ? tr("Kilidi kaldır") : tr("Kilitle"), systemImage: isLocked ? "lock.fill" : "lock.open") {
                if isLocked || model.hasLockCode {
                    model.setLocked(!isLocked, category, in: kind)
                } else {
                    categoryToLock = category
                }
            }
            .foregroundStyle(isLocked ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            Button(isHidden ? tr("Göster") : tr("Gizle"), systemImage: isHidden ? "eye.slash" : "eye") {
                var ids = model.categoryRules.hidden(in: kind)
                if isHidden { ids.remove(category.id) } else { ids.insert(category.id) }
                model.setHiddenCategories(ids, in: kind)
            }
            .foregroundStyle(isHidden ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.tint))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

/// İlk kilitte sorulan yeni şifre.
private struct NewLockCode: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var category: MediaCategory?
    let onSave: (MediaCategory) -> Void
    @State private var code = ""
    @State private var hasFailed = false

    func body(content: Content) -> some View {
        content
            .alert(
                tr("Kategori şifresi belirle"), isPresented: Binding(get: { category != nil }, set: { if !$0 { category = nil } }),
                presenting: category
            ) { category in
                SecureField(tr("En az 4 rakam"), text: $code).keyboardType(.numberPad)
                Button(tr("Kaydet")) {
                    if code.count >= 4, model.setLockCode(code) { onSave(category) } else { hasFailed = true }
                    code = ""
                }
                Button(tr("Vazgeç"), role: .cancel) { code = "" }
            } message: { _ in
                Text(tr("Kilitli kategoriler bu şifreyle açılır."))
            }
            .alert(tr("Şifre kaydedilmedi"), isPresented: $hasFailed) {
            } message: {
                Text(tr("En az 4 rakam yazıp yeniden dene."))
            }
    }
}

/// Kategoriler kilitliyken ayar sayfasında görünür.
struct LockedCategoriesPrompt: View {
    @State private var asksCode = false

    var body: some View {
        ContentUnavailableView {
            Label(tr("Kategoriler kilitli"), systemImage: "lock")
        } description: {
            Text(tr("Değiştirmek için şifreni gir."))
        } actions: {
            Button(tr("Şifreyi gir")) { asksCode = true }.mainButton()
        }
        .modifier(UnlockAlert(isPresented: $asksCode))
    }
}

/// Şifreyi sorar. Unutulursa kilit, telefonun kendi kilidiyle kaldırılır.
struct UnlockAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    @State private var code = ""
    @State private var isWrong = false

    func body(content: Content) -> some View {
        content
            .alert(tr("Kategori şifresi"), isPresented: $isPresented) {
                SecureField(tr("Şifre"), text: $code).keyboardType(.numberPad)
                Button(tr("Aç")) {
                    isWrong = !model.unlockCategories(code)
                    code = ""
                }
                Button(tr("Vazgeç"), role: .cancel) { code = "" }
            }
            .alert(tr("Şifre yanlış"), isPresented: $isWrong) {
                Button(tr("Yeniden dene")) { isPresented = true }
                Button(tr("Şifremi unuttum")) { Task { await reset() } }
                Button(tr("Vazgeç"), role: .cancel) {}
            } message: {
                Text(tr("Unuttuysan kilitleri iPhone'unun kendi şifresiyle kaldırabilirsin."))
            }
    }

    private func reset() async {
        let isOwner = try? await LAContext().evaluatePolicy(
            .deviceOwnerAuthentication, localizedReason: tr("Kategori kilitlerini kaldırmak için"))
        if isOwner == true { model.removeCategoryLocks() }
    }
}

/// Kilitli kategorileri açan ve yeniden kapatan araç çubuğu düğmesi.
struct CategoryLockButton: View {
    @Environment(AppModel.self) private var model
    @State private var asksCode = false

    var body: some View {
        if model.categoryRules.hasLocks, model.hasLockCode {
            Button(
                model.isLocked ? tr("Kilitli kategorileri aç") : tr("Kategorileri kilitle"),
                systemImage: model.isLocked ? "lock" : "lock.open"
            ) {
                if model.isLocked { asksCode = true } else { model.lockCategories() }
            }
            .modifier(UnlockAlert(isPresented: $asksCode))
        }
    }
}
