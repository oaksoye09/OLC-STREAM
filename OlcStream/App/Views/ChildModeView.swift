import LocalAuthentication
import StreamCore
import SwiftUI

/// Ayarlar > Çocuk modu: görünecek kategoriler ve başlatma düğmesi.
struct ChildModeSettings: View {
    @Environment(AppModel.self) private var model
    @State private var kind = MediaKind.live
    @State private var search = ""
    @State private var asksNewCode = false
    @State private var code = ""
    @State private var hasFailed = false
    @State private var time = ChildTime.shared

    var body: some View {
        Group {
            if model.isLocked { LockedCategoriesPrompt() } else { list }
        }
        .navigationTitle("Çocuk modu")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        let hidden = model.categoryRules.hidden(in: kind)
        let all = model.allCategories(of: kind).filter { !$0.isAdult && !hidden.contains($0.id) }
        let shown = search.isEmpty ? all : all.filter { $0.name.localizedStandardContains(search) }
        let chosen = model.categoryRules.forChildren(in: kind)
        return List {
            Section {
                Button("Çocuk modunu başlat", systemImage: "play.fill") {
                    if model.hasLockCode { model.startChildMode() } else { asksNewCode = true }
                }
                .disabled(!model.categoryRules.hasChildCategories)
            } footer: {
                Text("Yalnızca aşağıda seçtiğin kategoriler görünür. Ayarlar, arama ve öteki sekmeler kapanır. Çıkmak için şifre gerekir.")
            }
            Section {
                Stepper(ChildTime.name(time.limit), value: $time.limit, in: 0...480, step: 15)
            } header: {
                Text("Günlük süre sınırı")
            } footer: {
                Text("Uygulama çocuk modunda açık kaldıkça sayılır. Süre bitince yayın kapanır, ertesi gün baştan başlar.")
            }
            Section {
                Picker("Bölüm", selection: $kind) {
                    ForEach(MediaKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Button("Çocuk kategorilerini seç", systemImage: "checklist") {
                    model.setChildCategories(chosen.union(all.filter(\.isForChildren).map(\.id)), in: kind)
                }
                .disabled(!all.contains { $0.isForChildren && !chosen.contains($0.id) })
            } footer: {
                Text("Adında çocuk, çizgi veya animasyon geçenleri seçer. Listeyi sen de değiştirebilirsin.")
            }
            Section {
                ForEach(shown) { category in
                    Toggle(category.shownName, isOn: Binding(
                        get: { chosen.contains(category.id) }, set: { choose(category, $0) }))
                }
            } header: {
                if !all.isEmpty { Text("\(chosen.count) kategori seçili") }
            }
        }
        .searchable(text: $search, prompt: "Kategori ara")
        .overlay {
            if all.isEmpty { ContentUnavailableView("Bu bölümde kategori yok", systemImage: "tray") }
        }
        .task(id: kind) { await model.loadIfNeeded(kind) }
        .alert("Şifre belirle", isPresented: $asksNewCode) {
            SecureField("En az 4 rakam", text: $code).keyboardType(.numberPad)
            Button("Başlat") {
                if code.count >= 4, model.setLockCode(code) { model.startChildMode() } else { hasFailed = true }
                code = ""
            }
            Button("Vazgeç", role: .cancel) { code = "" }
        } message: {
            Text("Çocuk modundan bu şifreyle çıkılır. Kategori kilidi de aynı şifreyi kullanır.")
        }
        .alert("Şifre kaydedilmedi", isPresented: $hasFailed) {
        } message: {
            Text("En az 4 rakam yazıp yeniden dene.")
        }
    }

    private func choose(_ category: MediaCategory, _ isOn: Bool) {
        var ids = model.categoryRules.forChildren(in: kind)
        if isOn { ids.insert(category.id) } else { ids.remove(category.id) }
        model.setChildCategories(ids, in: kind)
    }
}

/// Çocuk modu açıkken uygulamanın tamamı: yalnızca seçilen kategoriler.
struct ChildModeView: View {
    private struct Place: Hashable {
        let kind: MediaKind
        let id: String
    }

    @Environment(AppModel.self) private var model
    @State private var asksCode = false
    @State private var code = ""
    @State private var isWrong = false
    @State private var time = ChildTime.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if time.isOver { timeOver } else { content }
        }
        .task(id: scenePhase) {
            time.startDay()
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let start = ContinuousClock.now
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { return }
                time.add(min(start.duration(to: .now) / .seconds(1), 15))
            }
        }
        .alert("Şifreyi gir", isPresented: $asksCode) {
            SecureField("Şifre", text: $code).keyboardType(.numberPad)
            Button("Çık") {
                isWrong = !model.endChildMode(code)
                code = ""
            }
            Button("Vazgeç", role: .cancel) { code = "" }
        }
        .alert("Şifre yanlış", isPresented: $isWrong) {
            Button("Yeniden dene") { asksCode = true }
            Button("Şifremi unuttum") { Task { await leaveAsOwner() } }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Unuttuysan iPhone'unun kendi şifresiyle çıkabilirsin.")
        }
    }

    private var timeOver: some View {
        ContentUnavailableView {
            Label("Bugünkü süre bitti", systemImage: "moon.zzz")
        } description: {
            Text("Yarın yeniden izleyebilirsin.")
        } actions: {
            Button("Çocuk modundan çık", systemImage: "lock") { leave() }.mainButton()
        }
    }

    private var content: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(kinds, id: \.self) { shelves($0) }
                    if isWaiting { ProgressView("Yükleniyor").frame(maxWidth: .infinity, minHeight: 200) }
                }
                .padding(.vertical)
            }
            .navigationTitle("Çocuk modu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Çocuk modundan çık", systemImage: "lock") { leave() } }
            .mediaDestinations()
            .navigationDestination(for: Place.self) { place in
                let section = model.catalog(of: place.kind)?.sections.first { $0.id == place.id }
                CategoryView(title: section?.category.name ?? "", items: section?.items ?? [])
            }
        }
        .measuresScreen()
        .cardZoomRoot()
        // Radyonun düğmeleri burada görünmez, arkada çalıp kalmasın.
        .onAppear { RadioPlayer.shared.stop() }
        .task { for kind in kinds { await model.loadIfNeeded(kind) } }
    }

    private var kinds: [MediaKind] {
        MediaKind.allCases.filter { !model.categoryRules.forChildren(in: $0).isEmpty }
    }

    private var isWaiting: Bool {
        kinds.allSatisfy { model.catalog(of: $0) == nil } && kinds.contains { model.isLoading($0) }
    }

    @ViewBuilder
    private func shelves(_ kind: MediaKind) -> some View {
        let sections = (model.catalog(of: kind)?.sections ?? []).filter { !$0.items.isEmpty }
        ForEach(sections) { section in
            Shelf(title: section.category.shownName) {
                NavigationLink("Tümü", value: Place(kind: kind, id: section.id))
            } content: {
                ForEach(section.items.prefix(12)) { item in
                    if kind == .live { ChannelCard(item: item) } else { PosterCell(item: item).posterWidth() }
                }
            }
        }
    }

    /// Kayıtlı şifre yoksa iPhone'un kendi şifresi sorulur.
    private func leave() {
        if model.hasLockCode { asksCode = true } else { Task { await leaveAsOwner() } }
    }

    private func leaveAsOwner() async {
        let isOwner = try? await LAContext().evaluatePolicy(
            .deviceOwnerAuthentication, localizedReason: "Çocuk modundan çıkmak için")
        if isOwner == true { model.endChildModeAsOwner() }
    }
}
