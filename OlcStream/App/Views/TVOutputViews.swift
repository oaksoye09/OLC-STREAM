import StreamCore
import AVKit
import SwiftUI

/// Oynatıcıdaki "Televizyona gönder" düğmesinin açtığı sayfa.
struct TVOutputSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var output = TVOutput.shared
    @State private var picker = AVRoutePickerView()

    var body: some View {
        NavigationStack {
            List {
                airPlay
                chromecast
            }
            .navigationTitle(tr("Televizyona gönder"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Kapat"), systemImage: "xmark") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .task { await output.search() }
    }

    private var airPlay: some View {
        Section {
            HStack {
                Button { press(in: picker) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AirPlay")
                        Text(tr("Apple TV ve AirPlay destekleyen televizyonlar")).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                RoutePicker(view: picker).frame(width: 44, height: 44)
            }
        } footer: {
            Text(tr("Televizyona görüntü gelmezse Denetim Merkezi'nden Ekran Yansıtma'yı aç."))
        }
    }

    private var chromecast: some View {
        Section {
            ForEach(output.devices, id: \.self) { device in
                Button {
                    output.choose(device)
                    dismiss()
                } label: {
                    HStack {
                        Text(device.name)
                        Spacer()
                        if output.chosen === device { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if output.chosen != nil {
                Button(tr("Telefona geri al")) {
                    output.choose(nil)
                    dismiss()
                }
            }
            if output.devices.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(tr("Televizyon aranıyor")).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(tr("Chromecast ve Google TV"))
        } footer: {
            Text(tr("Televizyon ve telefon aynı Wi-Fi'da olmalı. Yayın sürerken uygulama açık kalmalı."))
        }
    }

    /// iPhone'un AirPlay listesi yalnızca kendi düğmesiyle açılır.
    private func press(in view: UIView) {
        for part in view.subviews {
            if let button = part as? UIButton { return button.sendActions(for: .touchUpInside) }
            press(in: part)
        }
    }
}

private struct RoutePicker: UIViewRepresentable {
    let view: AVRoutePickerView

    func makeUIView(context: Context) -> AVRoutePickerView {
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Chromecast'e gönderilen yayının telefonda görünen yazısı.
struct TVOutputNotice: View {
    @State private var output = TVOutput.shared
    @State private var floating = FloatNotice.shared

    var body: some View {
        if let text = floating.text {
            Label(text, systemImage: floating.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.black.opacity(0.6), in: .capsule)
                .allowsHitTesting(false)
        } else if let device = output.chosen {
            Label(tr("\(device.name) cihazında oynuyor"), systemImage: "tv")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.black.opacity(0.6), in: .capsule)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// Seçim sayfasını gösterir, yayın başka cihaza geçince `reopen` ile ona uygun oynatıcıda yeniden açar.
    func sendsToTV(isChoosing: Binding<Bool>, usesEmbedded: @escaping () -> Bool, reopen: @escaping () -> Void) -> some View {
        modifier(SendsToTV(isChoosing: isChoosing, usesEmbedded: usesEmbedded, reopen: reopen))
    }
}

private struct SendsToTV: ViewModifier {
    @Binding var isChoosing: Bool
    let usesEmbedded: () -> Bool
    let reopen: () -> Void
    @State private var output = TVOutput.shared

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isChoosing) { TVOutputSheet() }
            .onChange(of: output.chosen.map { ObjectIdentifier($0) }) { reopen() }
            .onChange(of: output.isAirPlay) { _, isAirPlay in
                // Gömülü oynatıcılar AirPlay'e yalnızca ses verir.
                if isAirPlay, output.chosen == nil, usesEmbedded() { reopen() }
            }
    }
}
