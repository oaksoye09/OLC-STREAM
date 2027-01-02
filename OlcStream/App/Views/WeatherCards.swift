import StreamCore
import SwiftUI

/// Hava sayfasındaki rüzgâr pusulası, güneşin yolu ve ayın durumu.
struct WeatherCards: View {
    let details: WeatherDetails
    var spot: MoonSky.Spot?
    var openWind: () -> Void = {}
    var openMoon: () -> Void = {}

    var body: some View {
        if let wind = details.wind {
            Section(tr("Rüzgâr")) {
                Button(action: openWind) { windRow(wind).contentShape(.rect) }.buttonStyle(.plain)
            }
        }
        Section(tr("Ay")) {
            Button(action: openMoon) { moonRow.contentShape(.rect) }.buttonStyle(.plain)
        }
        if let day = details.days.first, let sunrise = day.sunrise, let sunset = day.sunset, sunrise < sunset {
            Section(tr("Güneş")) { sunRow(start: day.start, sunrise: sunrise, sunset: sunset) }
        }
    }

    private func windRow(_ wind: Double) -> some View {
        HStack(spacing: 20) {
            VStack(spacing: 10) {
                LabeledContent(tr("Rüzgâr"), value: speed(wind))
                Divider().overlay(.white.opacity(0.2))
                if let gust = details.gust { 
                    LabeledContent(tr("Ani rüzgâr"), value: speed(gust))
                    Divider().overlay(.white.opacity(0.2))
                }
                if let direction = details.direction {
                    LabeledContent(tr("Yön"), value: "\(Int(direction.rounded()))° \(WeatherDetails.compassPoint(direction))")
                }
            }
            if let direction = details.direction { WindCompass(direction: direction, speed: wind) }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func sunRow(start: Date, sunrise: Date, sunset: Date) -> some View {
        VStack(spacing: 10) {
            TimelineView(.everyMinute) { context in
                SunPath(start: start, sunrise: sunrise, sunset: sunset, now: context.date).frame(height: 90)
            }
            HStack {
                Label(clock(sunrise), systemImage: "sunrise")
                Spacer()
                Text(length(sunset.timeIntervalSince(sunrise))).foregroundStyle(.secondary)
                Spacer()
                Label(clock(sunset), systemImage: "sunset")
            }
            .font(.subheadline.monospacedDigit())
            if let spot {
                let light = MoonSky.sunCrossings(on: DateInterval(start: start, duration: 86_400), spot: spot, degrees: -6)
                Divider().overlay(.white.opacity(0.2))
                if let first = light.rise { LabeledContent(tr("İlk ışıklar"), value: clock(first)) }
                if let last = light.set { LabeledContent(tr("Son ışıklar"), value: clock(last)) }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var moonRow: some View {
        let moon = MoonPhase(at: .now)
        let days = MoonPhase.daysToFull(from: .now)
        return HStack(spacing: 20) {
            VStack(spacing: 10) {
                Text(moon.fullTitle).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                LabeledContent(tr("Aydınlık"), value: tr("%\(MoonPhase.light(at: .now))"))
                Divider().overlay(.white.opacity(0.2))
                if let rise = moonrise {
                    LabeledContent(tr("Doğuşu"), value: clock(rise))
                    Divider().overlay(.white.opacity(0.2))
                }
                LabeledContent(tr("Dolunay"), value: days == 0 ? tr("Bugün") : tr("\(days) gün sonra"))
            }
            MoonPicture(date: .now, spot: spot).frame(width: 128, height: 128)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    /// Bugün doğuyorsa doğduğu, yoksa yarın doğacağı an.
    private var moonrise: Date? {
        guard let spot else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = details.timeZone
        let start = calendar.startOfDay(for: .now)
        return MoonSky.moonCrossings(on: DateInterval(start: start, duration: 86_400), spot: spot).rise
            ?? MoonSky.moonCrossings(on: DateInterval(start: start.addingTimeInterval(86_400), duration: 86_400), spot: spot).rise
    }

    private func speed(_ value: Double) -> String { tr("\(Int(value.rounded())) km/sa") }

    private func clock(_ date: Date) -> String {
        let style = Date.FormatStyle(locale: AppLanguage.locale, timeZone: details.timeZone)
        return date.formatted(style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    private func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return tr("\(minutes / 60) sa \(minutes % 60) dk gündüz")
    }
}

/// Yuvarlak uç rüzgârın geldiği, ok gittiği yönü gösterir.
private struct WindCompass: View {
    /// Rüzgârın geldiği yön, derece.
    let direction: Double
    let speed: Double
    private let size: CGFloat = 136

    var body: some View {
        ZStack {
            ticks
            ForEach(Array(["K", "D", "G", "B"].enumerated()), id: \.offset) { index, name in
                let turn = Angle(degrees: Double(index) * 90)
                Text(name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(-turn)
                    .offset(y: 8 - size / 2)
                    .rotationEffect(turn)
            }
            arrow.rotationEffect(.degrees(direction))
            VStack(spacing: -2) {
                Text("\(Int(speed.rounded()))").font(.title2.weight(.bold).monospacedDigit())
                Text(tr("km/sa")).font(.caption)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var ticks: some View {
        Canvas { context, area in
            let middle = CGPoint(x: area.width / 2, y: area.height / 2)
            for step in 0..<120 {
                let degrees = Double(step) * 3
                // Harflerin yeri boş kalır.
                let toLetter = abs(degrees.truncatingRemainder(dividingBy: 90) - 45)
                guard toLetter <= 34 else { continue }
                let isStrong = step % 10 == 0
                let angle = degrees * .pi / 180
                var tick = Path()
                for radius in [area.width / 2 - 2, area.width / 2 - 13] {
                    let point = CGPoint(x: middle.x + sin(angle) * radius, y: middle.y - cos(angle) * radius)
                    if tick.isEmpty { tick.move(to: point) } else { tick.addLine(to: point) }
                }
                context.stroke(tick, with: .color(.white.opacity(isStrong ? 0.55 : 0.25)), lineWidth: isStrong ? 1.5 : 1)
            }
        }
    }

    private var arrow: some View {
        VStack(spacing: 0) {
            Circle().frame(width: 12, height: 12)
            Rectangle().frame(width: 2.5, height: 20)
            Spacer()
            Rectangle().frame(width: 2.5, height: 18)
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 13)).offset(y: -2)
        }
    }
}

/// Güneşin gün boyunca ufka göre yolu ve şimdiki yeri.
private struct SunPath: View {
    let start: Date
    let sunrise: Date
    let sunset: Date
    let now: Date

    private static let day: Double = 24 * 60 * 60

    /// Güneşin yüksekliği, öğlen 1, gece yarısı -1.
    private func height(_ seconds: Double) -> Double {
        let noon = (sunrise.timeIntervalSince(start) + sunset.timeIntervalSince(start)) / 2
        return cos((seconds - noon) / Self.day * 2 * .pi)
    }

    var body: some View {
        Canvas { context, size in
            func point(_ seconds: Double) -> CGPoint {
                let y = 8 + (1 - height(seconds)) / 2 * (size.height - 16)
                return CGPoint(x: seconds / Self.day * size.width, y: y)
            }
            var path = Path()
            path.move(to: point(0))
            for step in 1...96 { path.addLine(to: point(Double(step) / 96 * Self.day)) }
            let horizon = point(sunrise.timeIntervalSince(start)).y
            var above = context
            above.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)))
            above.stroke(path, with: .color(.orange), lineWidth: 3)
            var below = context
            below.clip(to: Path(CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)))
            below.stroke(path, with: .color(.gray.opacity(0.5)), lineWidth: 3)
            let line = Path(CGRect(x: 0, y: horizon, width: size.width, height: 1))
            context.fill(line, with: .color(.gray.opacity(0.6)))

            let seconds = min(max(now.timeIntervalSince(start), 0), Self.day)
            let sun = point(seconds)
            let isUp = now >= sunrise && now <= sunset
            let dot = Path(ellipseIn: CGRect(x: sun.x - 7, y: sun.y - 7, width: 14, height: 14))
            context.fill(dot, with: .color(isUp ? .orange : .gray))
        }
        .accessibilityHidden(true)
    }
}

/// Eklenen şehirler ve şimdiki havaları. Dokunulan şehir hava sayfasında açılır.
struct WeatherPlacesView: View {
    @Environment(WeatherModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var known: [String: PlaceWeather] = [:]
    @State private var text = ""
    @State private var isSearching = false
    @State private var notFound = false

    var body: some View {
        List {
            Section {
                Button {
                    if model.place != nil { model.useCurrentLocation() }
                    dismiss()
                } label: { currentRow }
                ForEach(model.places) { place in
                    Button {
                        model.choose(place)
                        dismiss()
                    } label: { row(place) }
                }
                .onDelete { model.removePlaces(at: $0) }
                .onMove { model.movePlaces(from: $0, to: $1) }
            } footer: {
                Text(tr("Seçtiğin şehir, uygulamadaki hava satırında ve hava bildirimlerinde de kullanılır. Silmek için sola kaydır."))
            }
            Section {
                HStack {
                    TextField(tr("İl veya ilçe yaz"), text: $text).autocorrectionDisabled().onSubmit(add)
                    if isSearching {
                        ProgressView()
                    } else {
                        Button(tr("Ekle"), action: add).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                if notFound {
                    Text(tr("Bu yer bulunamadı. İlle birlikte yazmayı dene, örneğin: Kadıköy, İstanbul.")).font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(tr("Şehirler"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.places.count) { known = await model.placeWeather() }
    }

    private var currentRow: some View {
        HStack(spacing: 12) {
            Label(tr("Mevcut konum"), systemImage: "location.fill").foregroundStyle(Color.primary)
            Spacer()
            if model.place == nil {
                if let weather = model.weather { Text(weather.temperatureText).font(.title2).foregroundStyle(Color.primary) }
                check
            }
        }
        .frame(minHeight: 44)
    }

    private func row(_ place: WeatherModel.Place) -> some View {
        let now = known[place.id]
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).font(.headline).foregroundStyle(Color.primary)
                if let now { Text(summary(now)).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer()
            if let now {
                Image(systemName: now.weather.symbol).foregroundStyle(.secondary)
                Text(now.weather.temperatureText).font(.title2).foregroundStyle(Color.primary)
            }
            if model.place == place { check }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var check: some View {
        Image(systemName: "checkmark").accessibilityLabel(tr("Seçili"))
    }

    private func summary(_ now: PlaceWeather) -> String {
        let range = now.high.flatMap { high in now.low.map { "\(Int($0.rounded()))° / \(Int(high.rounded()))°" } }
        return [now.weather.summary, range].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func add() {
        let name = text.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !isSearching else { return }
        isSearching = true
        notFound = false
        Task {
            let isFound = await model.choosePlace(name)
            notFound = !isFound
            if isFound { text = "" }
            isSearching = false
        }
    }
}
