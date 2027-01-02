import StreamCore
import SwiftUI

/// Olc Enhance'in ana düğmesi ve ayarları. Oynatıcıdaki pencerede ve ayar sayfalarında aynı satırlar kullanılır.
struct EnhancementRows: View {
    @Binding var plan: EnhancementPlan
    var limits = EnhancementLimits()
    /// Oynatıcının küçük penceresinde yazılar ufaktır, ayar sayfasında satırlar öteki satırlarla aynıdır, simge de yoktur.
    var isPanel = false

    var body: some View {
        row(PictureEnhancement.name, symbol: "sparkles") {
            Toggle(PictureEnhancement.name, isOn: $plan.isEnabled).labelsHidden()
        }
        Group {
            row(tr("Kare hızı artırma"), symbol: "gauge.with.dots.needle.67percent", limit: limits.frames, note: plan.addsFrames ? limits.framesNote : nil) {
                if limits.frames == nil, !plan.addsFrames || limits.framesNote == nil, let change = limits.frameChange {
                    Text(change).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                toggle(tr("Kare hızı artırma"), $plan.addsFrames, limit: limits.frames)
            }
            row(tr("Çözünürlük yükseltme"), symbol: "arrow.up.left.and.arrow.down.right", limit: limits.size) {
                toggle(tr("Çözünürlük yükseltme"), $plan.enlarges, limit: limits.size)
            }
            row(tr("Renk iyileştirme"), symbol: "circle.lefthalf.filled", limit: limits.color, note: limits.colorNote) {
                ChoiceStepper(title: "renk", choices: EnhancementColor.allCases, choice: $plan.color, name: \.name, isPanel: isPanel)
            }
            if plan.color != .off {
                row(tr("Renk gücü"), symbol: "slider.horizontal.3", limit: limits.color) {
                    ChoiceStepper(title: tr("renk gücü"), choices: EnhancementStrength.allCases, choice: $plan.colorStrength, name: \.name, isPanel: isPanel)
                }
            }
            row(tr("Keskinlik artırma"), symbol: "triangle.lefthalf.filled", limit: limits.sharpness) {
                toggle(tr("Keskinlik artırma"), $plan.sharpens, limit: limits.sharpness)
            }
            // MDK'nın süzgecinin gücü değişmez.
            if plan.sharpens, limits.hasSharpnessStrength {
                row(tr("Keskinlik gücü"), symbol: "slider.horizontal.3", limit: limits.sharpness) {
                    ChoiceStepper(title: tr("keskinlik gücü"), choices: EnhancementStrength.allCases, choice: $plan.sharpness, name: \.name, isPanel: isPanel)
                }
            }
        }
        .disabled(!plan.isEnabled)
        .opacity(plan.isEnabled ? 1 : 0.4)
    }

    /// Bu yayında çalışmayan seçenek kapalı görünür, seçim sonraki yayın için saklı kalır.
    private func toggle(_ title: String, _ choice: Binding<Bool>, limit: String?) -> some View {
        Toggle(title, isOn: limit == nil ? choice : .constant(false)).labelsHidden()
    }

    private func row(
        _ title: String, symbol: String, limit: String? = nil, note: String? = nil, @ViewBuilder control: () -> some View
    ) -> some View {
        HStack(spacing: 10) {
            if isPanel { Image(systemName: symbol).frame(width: 24).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(isPanel ? .subheadline.weight(.medium) : .body)
                if let text = limit ?? note { Text(text).font(.caption2).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            control()
        }
        .disabled(limit != nil)
        .opacity(limit == nil ? 1 : 0.5)
    }
}

/// Oklarla sırayla değişen seçim.
private struct ChoiceStepper<Choice: Equatable>: View {
    let title: String
    let choices: [Choice]
    @Binding var choice: Choice
    let name: (Choice) -> String
    let isPanel: Bool

    var body: some View {
        HStack(spacing: 0) {
            step(tr("Önceki \(title)"), "chevron.left", by: -1)
            Text(name(choice)).font(isPanel ? .subheadline.weight(.semibold) : .body).lineLimit(1).minimumScaleFactor(0.7).frame(width: isPanel ? 78 : 88)
            step(tr("Sonraki \(title)"), "chevron.right", by: 1)
        }
        // Ayar sayfasında satır, anahtarlı satırlarla aynı yükseklikte kalır.
        .padding(.vertical, isPanel ? 0 : -4)
    }

    private func step(_ label: String, _ symbol: String, by offset: Int) -> some View {
        let next = (choices.firstIndex(of: choice) ?? 0) + offset
        return Button {
            if choices.indices.contains(next) { choice = choices[next] }
        } label: {
            Image(systemName: symbol).font(.footnote.weight(.bold)).frame(width: 36, height: 36).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!choices.indices.contains(next))
        .opacity(choices.indices.contains(next) ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}

/// Dokununca hepsini açıp kapatır, basılı tutunca ayarları gösterir. Bir seçenek bu yayında çalışırken dolu görünür.
struct EnhanceButton: View {
    @Binding var isOpen: Bool
    @Enhancement private var plan
    let showsName: Bool
    /// Düğmeler gizlenmesin diye basıldığını bildirir.
    var pressed: () -> Void = {}
    /// Yayının ölçüleri oynarken değiştiği için iki saniyede bir okunur.
    let limits: () -> EnhancementLimits

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in label(isActive: limits().allows(plan)) }
            .contentShape(.rect)
            .onTapGesture(perform: toggle)
            .onLongPressGesture(minimumDuration: 0.4) { isOpen = true }
            .sensoryFeedback(.selection, trigger: isOpen)
            .sensoryFeedback(.selection, trigger: plan.isEnabled)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(PictureEnhancement.name)
            .accessibilityValue(plan.isOn ? tr("Açık") : tr("Kapalı"))
            .accessibilityAction { toggle() }
            .accessibilityAction(named: "Ayarlar") { isOpen = true }
            .popover(isPresented: $isOpen) { panel }
    }

    /// Açınca bu yayında değişen bir şey olmayacaksa nedeni görünsün diye ayarlar açılır.
    private func toggle() {
        pressed()
        var next = $plan.wrappedValue
        next.isEnabled = !limits().allows(plan)
        $plan.wrappedValue = next
        if next.isEnabled, !limits().allows(next) { isOpen = true }
    }

    @ViewBuilder
    private func label(isActive: Bool) -> some View {
        if showsName {
            Label(PictureEnhancement.name, systemImage: "sparkles")
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isActive ? .black : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.white.opacity(isActive ? 0.95 : 0.2), in: .capsule)
        } else {
            Image(systemName: "sparkles")
                .foregroundStyle(isActive ? Color.yellow : .white)
                .frame(minWidth: 44, minHeight: 44)
        }
    }

    private var panel: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            VStack(spacing: 6) {
                Group { EnhancementRows(plan: $plan, limits: limits(), isPanel: true) }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
            }
        }
        .padding(10)
        .frame(width: 340)
        .labelStyle(.titleAndIcon)
        .environment(\.colorScheme, .dark)
        .presentationBackground(Color(white: 0.08))
        .presentationCompactAdaptation(.popover)
    }
}
