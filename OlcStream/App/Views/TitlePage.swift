import StreamCore
import SwiftUI

/// Film ve dizi sayfalarının ortak görünümü: büyük görsel, künye, düğmeler, konu ve oyuncular.
struct TitlePage<Poster: View, Actions: View, Sources: View, Extra: View>: View {
    let name: String
    let info: TitleInfo?
    /// Hesabın verdiği bilgi, tanıtım bilgisi bulunamazsa kullanılır.
    var facts: [String] = []
    var plot: String?
    var cast: String?
    var director: String?
    @ViewBuilder let poster: Poster
    @ViewBuilder let actions: Actions
    /// Hesap seçimi.
    @ViewBuilder let sources: Sources
    @ViewBuilder let extra: Extra
    @Environment(AppModel.self) private var model
    @State private var turkishPlot: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let background = info?.backgroundURL { TitleBackdrop(url: background) }
                HStack(alignment: .bottom, spacing: 16) {
                    poster
                        .frame(width: 120, height: 180)
                        .cardShape()
                    VStack(alignment: .leading, spacing: 8) {
                        Text(name).font(.title.bold())
                        RatingLabel(info: info)
                        Text(factLine).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)
                // Afiş, büyük görselin üstüne biner.
                .padding(.top, hasBackdrop ? -110 : 0)
                VStack(alignment: .leading, spacing: 12) {
                    actions
                    if let info, let trailer = info.trailer {
                        NavigationLink(value: trailer) {
                            Label(tr("Fragman"), systemImage: "play.rectangle").frame(maxWidth: .infinity)
                        }
                        .glassButton()
                        .controlSize(.large)
                    }
                }
                .padding(.horizontal)
                // Hesabın konusu Türkçe olabilir, bu yüzden önce o gösterilir.
                if let text = plot ?? turkishPlot ?? info?.plot { paragraph(tr("Konu"), text) }
                if !credits.isEmpty { creditBox }
                if !castNames.isEmpty { CastRow(names: castNames) }
                sources
                    .padding(.horizontal)
                extra
                if let page = info?.page {
                    Link(tr("IMDb sayfası"), destination: page).font(.footnote).padding(.horizontal)
                }
            }
            .padding(.bottom, 32)
        }
        .ignoresSafeArea(edges: hasBackdrop ? .top : [])
        // Ad görselin üstünde yazdığı için çubukta yinelenmez.
        .navigationTitle(hasBackdrop ? "" : name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: info?.id) {
            guard let info, plot == nil else { return }
            turkishPlot = await model.titles.turkishPlot(of: info)
        }
    }

    private var hasBackdrop: Bool { info?.backgroundURL != nil }

    private var factLine: String {
        guard let info else { return facts.joined(separator: " · ") }
        let genres = info.genres.prefix(3).map(\.shownValue).joined(separator: ", ")
        return [info.year.map(String.init), runtime, genres.isEmpty ? nil : genres]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// Kaynak süreyi İngilizce yazar ("119 min").
    private var runtime: String? { info?.runtime?.replacingOccurrences(of: "min", with: tr("dk")) }

    /// Hesabın listesi genellikle daha uzundur.
    private var castNames: [String] {
        let own = names(in: cast)
        let known = info?.cast ?? []
        var seen = Set<String>()
        return (own.count >= known.count ? own : known).filter { seen.insert($0).inserted }.prefix(15).map { $0 }
    }

    private func names(in text: String?) -> [String] {
        (text ?? "").split(whereSeparator: { ",/|".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var credits: [(label: String, value: String)] {
        let directors = info?.directors?.joined(separator: ", ") ?? names(in: director).joined(separator: ", ")
        let genres = info?.genres.map(\.shownValue).joined(separator: ", ") ?? ""
        let rating = info?.rating.map { "\($0.formatted(.number.precision(.fractionLength(1)))) / 10" } ?? ""
        return [
            (tr("Tür"), genres), (tr("IMDb puanı"), rating), (tr("Yönetmen"), directors),
            (tr("Yapım yılı"), info?.year.map(String.init) ?? ""), (tr("Süre"), runtime ?? ""),
        ].filter { !$0.1.isEmpty }
    }

    private var creditBox: some View {
        VStack(spacing: 0) {
            ForEach(Array(credits.enumerated()), id: \.offset) { offset, credit in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(credit.label).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(credit.value).multilineTextAlignment(.trailing)
                }
                .font(.subheadline)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
                if offset < credits.count - 1 { Divider().padding(.leading, 16) }
            }
        }
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 22))
        .padding(.horizontal)
    }

    private func paragraph(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }
}

/// Altı sayfaya karışan geniş görsel.
struct TitleBackdrop: View {
    let url: URL

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color(.secondarySystemBackground) }
            }
            .clipped()
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, Color(.systemBackground)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 220)
            }
            .accessibilityHidden(true)
    }
}

/// IMDb puanı. Puan bilinmiyorsa hiçbir şey göstermez.
struct RatingLabel: View {
    let info: TitleInfo?

    var body: some View {
        if let rating = info?.rating {
            HStack(spacing: 6) {
                Text("IMDb")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(red: 0.96, green: 0.77, blue: 0.09), in: .rect(cornerRadius: 4))
                Text(rating, format: .number.precision(.fractionLength(1))).font(.subheadline.bold())
            }
            .accessibilityElement(children: .combine)
        }
    }
}

extension TitleInfo {
    var trailer: WatchRequest? {
        guard let trailerID else { return nil }
        let video = WebVideo(id: trailerID, name: tr("Fragman: \(name)"))
        return WatchRequest(video: video, list: WebVideoList(title: tr("Fragman"), videos: [video]))
    }
}

/// Tanıtım sıralarındaki afiş.
struct TitleCard: View {
    let title: TitleInfo
    var number: Int?

    var body: some View {
        NavigationLink(value: title) {
            VStack(alignment: .leading, spacing: 4) {
                TitlePoster(title: title)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay(alignment: .topLeading) {
                        if let number {
                            Text(number, format: .number)
                                .font(.system(size: 46, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.6), radius: 5)
                                .padding(.leading, 10)
                                .padding(.top, 4)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if number != nil, let rating = title.listRating ?? title.rating { PosterRating(rating: rating) }
                    }
                    .cardShape()
                Text(title.name).font(.subheadline).lineLimit(1).padding(.top, 4)
                Text(title.year.map(String.init) ?? " ").font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.card)
    }
}

/// Trend sıralarında afişin köşesindeki puan.
private struct PosterRating: View {
    let rating: Double

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill").imageScale(.small).accessibilityHidden(true)
            Text(rating, format: .number.precision(.fractionLength(1)).locale(AppLanguage.locale))
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.black.opacity(0.7), in: .rect(cornerRadius: 8))
        .padding(6)
    }
}

struct TitlePoster: View {
    let title: TitleInfo

    var body: some View {
        Color.clear
            .overlay {
                AsyncImage(url: title.posterURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Rectangle().fill(.fill.secondary)
                            .overlay { Image(systemName: title.kind.symbol).foregroundStyle(.secondary) }
                    }
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Tanıtım sıralarından açılan sayfa. İçerik kullanıcının hesaplarındaysa oradan izlenir.
struct TitleView: View {
    @Environment(AppModel.self) private var model
    @Environment(Notifier.self) private var notifier
    let title: TitleInfo
    @State private var info: TitleInfo?
    /// Aranırken boştur.
    @State private var matches: [MediaItem]?

    var body: some View {
        TitlePage(name: title.name, info: info ?? title) {
            TitlePoster(title: title)
        } actions: {
            if let matches {
                if matches.isEmpty {
                    Text(tr("Hesaplarında bu adla bulunamadı. Listelerde başka bir adla kayıtlı olabilir."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    let isWaiting = notifier.isWaiting(for: info ?? title)
                    Button {
                        Task { await notifier.toggleWish(info ?? title) }
                    } label: {
                        Label(isWaiting ? tr("Gelince haber verilecek") : tr("Gelince haber ver"), systemImage: isWaiting ? "bell.fill" : "bell")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .controlSize(.large)
                } else {
                    ForEach(matches.prefix(8)) { item in
                        NavigationLink(value: item) {
                            VStack {
                                Label(title.kind == .series ? tr("Bölümler") : tr("İzle"), systemImage: "play.fill").font(.headline)
                                Text(source(of: item)).font(.caption).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .mainButton()
                        .controlSize(.large)
                    }
                }
            } else {
                ProgressView(tr("Hesaplarında aranıyor")).frame(maxWidth: .infinity)
            }
        } sources: {
            EmptyView()
        } extra: {
            EmptyView()
        }
        .task {
            guard matches == nil else { return }
            await model.loadIfNeeded(title.kind)
            info = try? await model.titles.complete(title)
            guard !Task.isCancelled else { return }
            let wanted = info ?? title
            let catalog = model.catalog(of: title.kind)
            // On binlerce ad karşılaştırılabilir, ekran bu sırada donmaz.
            matches = await Task.detached { catalog?.items(matching: wanted) ?? [] }.value
        }
    }

    private func source(of item: MediaItem) -> String {
        [model.sourceName(of: item), item.name].compactMap { $0 }.joined(separator: " · ")
    }
}
