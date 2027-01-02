import StreamCore
import SwiftUI

/// Bilgi çubuğunun görünümü, örnek resimlerden seçilir.
struct InfoBarStylePage: View {
    @AppStorage(LiveSettings.infoStyle) private var chosen = InfoBarStyle.flow

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 16)], spacing: 22) {
                ForEach(InfoBarStyle.allCases) { style in
                    let isChosen = style == chosen
                    Button { chosen = style } label: {
                        VStack(spacing: 10) {
                            InfoBarSample(style: style)
                                .clipShape(.rect(cornerRadius: 16))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16)
                                        .strokeBorder(
                                            isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.2)),
                                            lineWidth: isChosen ? 4 : 1)
                                }
                            HStack(spacing: 6) {
                                if isChosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                                Text(style.name).font(.headline)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(style.name)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding()
            Text(tr("Örnekler tam ekrandaki görünümdür. Akış'ta programlar yan yana dizilir, Köşe'de programın ne kadarının geçtiğini kanal resminin çevresindeki halka gösterir. Program bilgisi olmayan kanalda bunlar çıkmaz."))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.bottom)
        }
        .navigationTitle(tr("Canlı TV bilgi barı"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Gerçek bilgi çubuğunun küçültülmüş hali, uydurma bir kanalla.
private struct InfoBarSample: View {
    let style: InfoBarStyle
    private static let canvas = CGSize(width: 640, height: 360)

    var body: some View {
        Color.clear
            .aspectRatio(Self.canvas.width / Self.canvas.height, contentMode: .fit)
            .overlay {
                GeometryReader { box in
                    picture
                        .frame(width: Self.canvas.width, height: Self.canvas.height)
                        .scaleEffect(box.size.width / Self.canvas.width, anchor: .topLeading)
                }
            }
            .environment(\.colorScheme, .dark)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var picture: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(red: 0.3, green: 0.4, blue: 0.5), Color(red: 0.16, green: 0.26, blue: 0.22)],
                startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            ChannelInfo(
                channel: MediaItem(id: "ornek", kind: .live, name: "Olc Stream", artworkURL: nil, categoryID: ""),
                number: 7, source: nil, details: [tr("Canlı TV")], programmes: Self.programmes,
                facts: { StreamFacts(width: 1920, height: 1080, frameRate: 50, video: "H.264", audio: "AAC") },
                sample: style)
                .padding(20)
        }
    }

    private static var programmes: [Programme] {
        let start = Date.now.addingTimeInterval(-50 * 60)
        let first = start.addingTimeInterval(90 * 60)
        let second = first.addingTimeInterval(45 * 60)
        return [
            Programme(title: tr("Film"), start: start, end: first),
            Programme(title: tr("Haberler"), start: first, end: second),
            Programme(title: tr("Dizi"), start: second, end: second.addingTimeInterval(60 * 60)),
        ]
    }
}
