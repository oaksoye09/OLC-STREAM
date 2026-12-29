import StreamCore
import SwiftUI

/// Ayın o anki görüntüsü. Resimler NASA'nın ay haritasından ve yükseklik ölçümünden, altı derece arayla hazırlandı.
struct MoonPicture: View {
    let date: Date
    /// Bilinirse ay, oradan göründüğü gibi eğik durur.
    var spot: MoonSky.Spot?

    private static let count = 60

    var body: some View {
        let sky = MoonSky(at: date, spot: spot)
        let index = Int((sky.elongation / 360 * Double(Self.count)).rounded()) % Self.count
        Group {
            if let picture = UIImage(named: "ay-\(index < 10 ? "0" : "")\(index).jpg") {
                Image(uiImage: picture).resizable().scaledToFit()
            } else {
                Image(systemName: MoonPhase(at: date).symbol).resizable().scaledToFit()
            }
        }
        .clipShape(.circle)
        .rotationEffect(.degrees(sky.tilt))
        .accessibilityHidden(true)
    }
}

/// Ay sayfası: seçilen saatteki görünüşü, doğuşu, batışı, uzaklığı ve aylık takvimi.
struct MoonView: View {
    let spot: MoonSky.Spot?
    let timeZone: TimeZone
    @State private var base = Date.now
    /// Kaydırıcının saati, `base`den önce veya sonra.
    @State private var offset = 0.0
    @State private var month = Date.now

    private static let turkish = Locale(identifier: "tr_TR")

    private var date: Date { base.addingTimeInterval(offset * 3600) }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Self.turkish
        calendar.firstWeekday = 2
        return calendar
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: Self.turkish, timeZone: timeZone) }

    var body: some View {
        List {
            Section { picture.listRowBackground(Color.black) }
            Section { facts }
            Section("Takvim") { monthPage }
            Section {
                nextRow("Yeni ay", 0)
                nextRow("İlk dördün", 90)
                nextRow("Dolunay", 180)
                nextRow("Son dördün", 270)
            } header: {
                Text("Sıradakiler")
            } footer: {
                Text("Aydınlık bölümü, ayın bize bakan yüzünün ne kadarını güneşin aydınlattığıdır. Hava bulutluyken de değişmez. Görüntü: NASA.")
            }
        }
        .navigationTitle("Ay")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var picture: some View {
        VStack(spacing: 12) {
            MoonPicture(date: date, spot: spot).frame(width: 220, height: 220)
            Text(MoonPhase(at: date).fullTitle).font(.title3.weight(.semibold))
            Text(date.formatted(style.day().month(.wide).weekday(.wide).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
            Slider(value: $offset, in: -72...72, step: 1) { Text("Saat") }
            Button("Şimdiye dön") {
                base = .now
                month = .now
                offset = 0
            }
            .font(.subheadline)
            .opacity(offset == 0 && abs(base.timeIntervalSinceNow) < 3600 ? 0 : 1)
        }
        .foregroundStyle(.white)
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var facts: some View {
        LabeledContent("Aydınlık bölümü", value: "%\(MoonPhase.light(at: date))")
        if let spot, let day = calendar.dateInterval(of: .day, for: date) {
            let moon = MoonSky.moonCrossings(on: day, spot: spot)
            LabeledContent("Doğuşu", value: moon.rise.map(clock) ?? "Bugün doğmuyor")
            LabeledContent("Batışı", value: moon.set.map(clock) ?? "Bugün batmıyor")
        }
        LabeledContent("Uzaklığı", value: "\(Int(MoonSky(at: date).distance.rounded()).formatted(.number.locale(Self.turkish))) km")
    }

    private func nextRow(_ name: String, _ elongation: Double) -> some View {
        let next = MoonSky.next(elongation: elongation, after: date)
        return LabeledContent(name, value: next.formatted(style.day().month(.wide).weekday(.abbreviated)))
    }

    private func clock(_ date: Date) -> String {
        date.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    // MARK: - Takvim

    private var monthPage: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Önceki ay", systemImage: "chevron.left") { move(-1) }
                Spacer()
                Text(month.formatted(style.month(.wide).year())).font(.headline)
                Spacer()
                Button("Sonraki ay", systemImage: "chevron.right") { move(1) }
            }
            .labelStyle(.iconOnly)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                ForEach(Array(["P", "S", "Ç", "P", "C", "C", "P"].enumerated()), id: \.offset) { _, name in
                    Text(name).font(.caption2).foregroundStyle(.secondary)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 1) }
                }
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 8)
    }

    /// Ayın günleri, ilk haftanın boş yerleriyle.
    private var cells: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let empty = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        let days = (0..<count).map { calendar.date(byAdding: .day, value: $0, to: interval.start) }
        return Array(repeating: nil, count: empty) + days
    }

    private func cell(_ day: Date) -> some View {
        let isChosen = calendar.isDate(day, inSameDayAs: date)
        // Gece bakılan ay, günün akşamındaki halidir.
        let evening = day.addingTimeInterval(21 * 3600)
        return Button {
            base = evening
            offset = 0
        } label: {
            VStack(spacing: 4) {
                Text("\(calendar.component(.day, from: day))").font(.caption.monospacedDigit())
                MoonPicture(date: evening).frame(width: 26, height: 26)
            }
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background { if isChosen { RoundedRectangle(cornerRadius: 8).fill(.tint.opacity(0.35)) } }
            .contentShape(.rect)
        }
        .accessibilityLabel("\(day.formatted(style.day().month(.wide))), \(MoonPhase(at: evening).fullTitle)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func move(_ step: Int) {
        if let next = calendar.date(byAdding: .month, value: step, to: month) { month = next }
    }
}
