import SwiftUI

/// Olc Enhance'in dört ayarı. Oynatıcıdaki pencerede ve ayar sayfalarında aynı satırlar kullanılır.
struct EnhancementRows: View {
    @Binding var plan: EnhancementPlan
    var limits = EnhancementLimits()

    var body: some View {
        row("Kare Hızı Artırma", symbol: "gauge.with.dots.needle.67percent", limit: limits.frames, note: plan.addsFrames ? limits.framesNote : nil) {
            if limits.frames == nil, !plan.addsFrames || limits.framesNote == nil, let change = limits.frameChange {
                Text(change).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Toggle("Kare Hızı Artırma", isOn: $plan.addsFrames).labelsHidden()
        }
        row("Çözünürlük Yükseltme", symbol: "arrow.up.left.and.arrow.down.right", limit: limits.size) {
            Toggle("Çözünürlük Yükseltme", isOn: $plan.enlarges).labelsHidden()
        }
        row("Renk İyileştirme", symbol: "circle.lefthalf.filled", limit: limits.color) { colors }
        row("Keskinlik Artırma", symbol: "triangle.lefthalf.filled", limit: limits.sharpness) {
            Toggle("Keskinlik Artırma", isOn: $plan.sharpens).labelsHidden()
        }
    }

    private var colors: some View {
        HStack(spacing: 0) {
            step("Önceki renk", "chevron.left", by: -1)
            Text(plan.color.name).font(.subheadline.weight(.semibold)).frame(width: 66)
            step("Sonraki renk", "chevron.right", by: 1)
        }
    }

    private func step(_ name: String, _ symbol: String, by offset: Int) -> some View {
        let all = EnhancementColor.allCases
        let next = (all.firstIndex(of: plan.color) ?? 0) + offset
        return Button {
            if all.indices.contains(next) { plan.color = all[next] }
        } label: {
            Image(systemName: symbol).font(.footnote.weight(.bold)).frame(width: 36, height: 36).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!all.indices.contains(next))
        .opacity(all.indices.contains(next) ? 1 : 0.3)
        .accessibilityLabel(name)
    }

    private func row(
        _ title: String, symbol: String, limit: String?, note: String? = nil, @ViewBuilder control: () -> some View
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.medium))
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

/// Seçeneklerden biri açıkken dolu görünür, dokununca dört ayarlı pencere açılır.
struct EnhanceButton: View {
    @Binding var isOpen: Bool
    @Enhancement private var plan
    let showsName: Bool
    /// Pencere açılınca okunur, yayının ölçüleri oynarken değişir.
    let limits: () -> EnhancementLimits

    var body: some View {
        Button { isOpen = true } label: {
            if showsName {
                Label(PictureEnhancement.name, systemImage: "sparkles")
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(plan.isOn ? .black : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white.opacity(plan.isOn ? 0.95 : 0.2), in: .capsule)
            } else {
                Image(systemName: "sparkles").foregroundStyle(plan.isOn ? Color.yellow : .white)
            }
        }
        .accessibilityLabel(PictureEnhancement.name)
        .accessibilityValue(plan.isOn ? "Açık" : "Kapalı")
        .popover(isPresented: $isOpen) { panel }
    }

    private var panel: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            VStack(spacing: 6) {
                Group { EnhancementRows(plan: $plan, limits: limits()) }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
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
