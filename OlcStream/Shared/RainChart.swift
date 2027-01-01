import SwiftUI

/// Önümüzdeki bir saatte yağış. Uygulama ve hava widget'ı birlikte kullanır.
struct RainChart: View {
    let rates: [Double]
    /// Boşsa bulduğu yeri doldurur.
    var height: CGFloat? = 64
    var color = Color.cyan
    var spacing: CGFloat = 2
    var labelFont = Font.caption

    static func title(_ rates: [Double]) -> String {
        switch rates.max() ?? 0 {
        case ..<2.5: "Hafif yağış bekleniyor"
        case ..<7.5: "Orta şiddette yağış bekleniyor"
        default: "Şiddetli yağış bekleniyor"
        }
    }

    /// Şiddetli yağışın alt sınırı saatte 7,5 milimetredir, grafiğin tepesi en az orada durur.
    private var top: Double { max(7.5, rates.max() ?? 0) }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { space in
                ZStack(alignment: .bottomLeading) {
                    lines(in: space.size)
                    HStack(alignment: .bottom, spacing: spacing) {
                        ForEach(Array(rates.enumerated()), id: \.offset) { _, rate in
                            Capsule().fill(color).frame(height: rate >= 0.05 ? max(4, space.size.height * rate / top) : 2)
                                .opacity(rate >= 0.05 ? 1 : 0.3)
                        }
                    }
                }
            }
            .frame(height: height)
            ViewThatFits(in: .horizontal) {
                labels(["Şimdi", "15 dk", "30 dk", "45 dk", "60 dk"])
                labels(["Şimdi", "30 dk", "60 dk"])
            }
            .font(labelFont).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.title(rates))
    }

    private func labels(_ texts: [String]) -> some View {
        HStack(spacing: 0) {
            ForEach(texts, id: \.self) { label in
                Text(label).fixedSize()
                if label != "60 dk" { Spacer(minLength: 6) }
            }
        }
    }

    private func lines(in size: CGSize) -> some View {
        Path { path in
            for part in [0.0, 1.0 / 3, 2.0 / 3] {
                path.move(to: CGPoint(x: 0, y: size.height * part))
                path.addLine(to: CGPoint(x: size.width, y: size.height * part))
            }
        }
        .stroke(.quaternary, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
    }
}
