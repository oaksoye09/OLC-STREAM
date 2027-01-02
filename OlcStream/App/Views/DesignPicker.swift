import StreamCore
import SwiftUI

/// Tasarımların küçük çizimleriyle seçildiği sayfa.
struct DesignPicker<Design: Identifiable & Equatable, Sketch: View>: View {
    let title: String
    let footer: String
    let designs: [Design]
    let name: (Design) -> String
    let note: (Design) -> String
    @Binding var selection: Design
    @ViewBuilder let sketch: (Design) -> Sketch

    private let columns = [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 28) {
                ForEach(designs) { design in
                    Button { selection = design } label: { choice(design) }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(design == selection ? .isSelected : [])
                }
            }
            .padding()
            Text(footer)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
        }
        .sensoryFeedback(.selection, trigger: selection)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choice(_ design: Design) -> some View {
        let isChosen = design == selection
        return VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(1.1, contentMode: .fit)
                .overlay { sketch(design) }
                .clipShape(.rect(cornerRadius: 18))
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.15)), lineWidth: isChosen ? 3 : 1)
                }
                .accessibilityHidden(true)
            HStack(spacing: 6) {
                if isChosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
                Text(name(design)).font(.headline)
            }
            .padding(.top, 4)
            Text(note(design)).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
        }
        .contentShape(.rect)
    }
}

/// Çizimlerde görüntünün yerini tutan renk geçişleri.
enum SketchColor {
    static var blue: LinearGradient {
        LinearGradient(
        colors: [Color(red: 0.13, green: 0.22, blue: 0.45), Color(red: 0.38, green: 0.53, blue: 0.72), Color(red: 0.06, green: 0.1, blue: 0.2)],
        startPoint: .top, endPoint: .bottom)
    }
    static var orange: LinearGradient {
        LinearGradient(
        colors: [Color(red: 0.32, green: 0.11, blue: 0.2), Color(red: 0.82, green: 0.42, blue: 0.25), Color(red: 0.16, green: 0.07, blue: 0.1)],
        startPoint: .top, endPoint: .bottom)
    }
    static let maroon = Color(red: 0.3, green: 0.08, blue: 0.17)
}

struct HomeDesignPicker: View {
    @AppStorage(HomeDesign.storageKey) private var design = HomeDesign.standard

    var body: some View {
        DesignPicker(
            title: tr("Ana sayfa tasarımı"),
            footer: tr("Rafların hangileri olacağını ve sırasını Ayarlar > Ana sayfa'dan seçersin. Bütün tasarımlar ona uyar."),
            designs: HomeDesign.allCases, name: { $0.name }, note: { $0.note }, selection: $design
        ) { HomeSketch(design: $0) }
    }
}

private struct HomeSketch: View {
    let design: HomeDesign

    var body: some View {
        switch design {
        case .standard: standard
        case .cover: cover
        case .board: board
        case .page: page
        case .strip: strip
        }
    }

    private func box(_ color: some ShapeStyle, radius: CGFloat = 5) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(color)
    }

    private func cells(_ count: Int, opacity: Double = 0.16) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { _ in box(.white.opacity(opacity), radius: 3) }
        }
    }

    private var standard: some View {
        VStack(spacing: 7) {
            Rectangle().fill(SketchColor.blue).frame(maxHeight: .infinity)
            VStack(spacing: 7) {
                cells(5)
                cells(5)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 7)
        }
        .background(.black)
    }

    private var cover: some View {
        Rectangle().fill(SketchColor.orange)
            .overlay(alignment: .bottom) {
                VStack(spacing: 10) {
                    Capsule().fill(.white).frame(width: 76, height: 13)
                    cells(4, opacity: 0.25)
                        .frame(height: 28)
                        .padding(10)
                        .background(Color(red: 0.16, green: 0.07, blue: 0.1), in: UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
                }
            }
    }

    private var board: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                box(SketchColor.blue, radius: 9).gridCellColumns(2)
                box(.background, radius: 9)
            }
            GridRow {
                box(BoardStyle.green.color, radius: 9)
                box(BoardStyle.yellow.color, radius: 9)
                box(BoardStyle.pink.color, radius: 9)
            }
            GridRow {
                box(.background, radius: 9).gridCellColumns(2)
                box(BoardStyle.indigo.color, radius: 9)
            }
        }
        .padding(10)
        .background(BoardStyle.backdrop)
        .environment(\.colorScheme, .light)
    }

    private var page: some View {
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                Capsule().fill(.white)
                Capsule().fill(.white.opacity(0.25))
            }
            .frame(height: 13)
            box(SketchColor.blue, radius: 9)
            HStack(spacing: 4) {
                Capsule().fill(.white).frame(width: 12, height: 4)
                ForEach(0..<4, id: \.self) { _ in Circle().fill(.white.opacity(0.4)).frame(width: 4, height: 4) }
            }
        }
        .padding(10)
        .background(SketchColor.maroon)
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 7) {
            cells(9).frame(height: 18)
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
            Capsule().fill(.tint).frame(width: 52, height: 8)
            HStack(spacing: 6) {
                box(SketchColor.blue, radius: 8)
                box(SketchColor.orange, radius: 8)
            }
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
            cells(9).frame(height: 18)
        }
        .padding(10)
        .background(Color(white: 0.04))
    }
}
