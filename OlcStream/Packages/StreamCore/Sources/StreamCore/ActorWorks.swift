import Foundation

/// Bir oyuncunun oynadığı film ve diziler. Anahtar istemeyen açık kaynakları kullanır.
public struct ActorWorks: Sendable {
    private let http: any HTTPFetching
    private let guide: TitleGuide

    public init(http: any HTTPFetching) {
        self.http = http
        guide = TitleGuide(http: http)
    }

    /// En bilinenler. Hızlı gelir ama eksiktir ve adları yabancıdır.
    public func popular(_ actor: String) async throws -> [TitleInfo] {
        async let films = guide.search(actor, kind: .movie)
        async let series = guide.search(actor, kind: .series)
        // Aramada oyuncuyu anlatan belgeseller de çıkar.
        let found = try await (films + series).filter { !$0.name.searchKey.contains(actor.searchKey) }
        return await played(by: actor, in: found)
    }

    /// Arama, adı bulamayınca benzer yazılan filmleri döndürür ("Önder Selen" için "Under the Sun").
    /// Bu yüzden yalnızca oyuncu listesinde adı geçenler kalır.
    private func played(by actor: String, in titles: [TitleInfo]) async -> [TitleInfo] {
        let key = actor.titleKey
        let confirmed = await withTaskGroup(of: String?.self) { group in
            for title in titles {
                group.addTask { [guide] in
                    let cast = (try? await guide.info(title.id, kind: title.kind))?.cast ?? []
                    return cast.contains { $0.titleKey == key } ? title.id : nil
                }
            }
            var ids = Set<String>()
            for await id in group { if let id { ids.insert(id) } }
            return ids
        }
        return titles.filter { confirmed.contains($0.id) }
    }

    /// Vikiveri'deki bütün yapımlar, en bilinen başta. Türkçe adları da verir, cevabı birkaç saniye sürebilir.
    public func all(_ actor: String) async throws -> [TitleInfo] {
        var components = URLComponents(string: "https://query.wikidata.org/sparql")
        components?.queryItems = [URLQueryItem(name: "query", value: Self.query(actor))]
        guard let url = components?.url else { throw SourceError.invalidAddress }
        let headers = ["Accept": "application/sparql-results+json", "User-Agent": "OlcStream (iOS)"]
        let data = try await http.data(for: HTTPRequest(url: url, headers: headers))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw SourceError.unexpectedResponse }
        // Aynı adlı kişilerden en çok yapımı olan alınır.
        let people = Dictionary(grouping: answer.results.bindings) { $0.person.value }
        let works = people.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.value ?? []
        return works.compactMap(\.title)
    }

    private static func query(_ actor: String) -> String {
        let name = actor.filter { $0 != "\"" && $0 != "\\" && !$0.isNewline }
        return """
            SELECT ?person ?imdb (SAMPLE(?t) AS ?tr) (SAMPLE(?e) AS ?en) (SAMPLE(?o) AS ?original) \
            (MIN(YEAR(?d)) AS ?year) (MAX(?s) AS ?series) (MAX(?l) AS ?links) WHERE {
            VALUES ?name {"\(name)"@tr "\(name)"@en "\(name)"@mul}
            ?person rdfs:label ?name . ?f wdt:P161 ?person ; wdt:P345 ?imdb ; wikibase:sitelinks ?l .
            BIND(IF(EXISTS{VALUES ?c {wd:Q5398426 wd:Q1259759 wd:Q581714 wd:Q63952888} ?f wdt:P31 ?c},1,0) AS ?s)
            OPTIONAL{?f wdt:P577 ?d} OPTIONAL{?f wdt:P1476 ?o}
            OPTIONAL{?f rdfs:label ?t FILTER(LANG(?t)="tr")} OPTIONAL{?f rdfs:label ?e FILTER(LANG(?e)="en")}
            } GROUP BY ?person ?imdb ORDER BY DESC(?links) LIMIT 150
            """
    }

    private struct Answer: Decodable {
        struct Results: Decodable { let bindings: [Row] }
        let results: Results
    }

    private struct Row: Decodable {
        struct Value: Decodable { let value: String }
        let person: Value
        let imdb: Value
        let tr: Value?
        let en: Value?
        let original: Value?
        let year: Value?
        let series: Value?

        var title: TitleInfo? {
            guard imdb.value.hasPrefix("tt"), let name = (tr ?? original ?? en)?.value else { return nil }
            let shown = Self.plain(name)
            let other = [original, en].compactMap { $0.map { Self.plain($0.value) } }.first { $0.titleKey != shown.titleKey }
            return TitleInfo(
                id: imdb.value, kind: series?.value == "1" ? .series : .movie, name: shown,
                year: year.flatMap { Int($0.value) },
                posterURL: URL(string: "https://images.metahub.space/poster/small/\(imdb.value)/img"),
                backgroundURL: nil, logoURL: nil, rating: nil, plot: nil, genres: [], cast: [], runtime: nil,
                tmdbID: nil, trailerID: nil, originalName: other)
        }

        /// "Maria (film, 2024)" başlığındaki açıklama adın parçası değildir.
        private static func plain(_ name: String) -> String {
            guard name.hasSuffix(")"), let open = name.range(of: " (", options: .backwards) else { return name }
            return String(name[..<open.lowerBound])
        }
    }
}

/// Hesaplardaki film veya dizilerin ada göre dizini. Çok sayıda yapım aranacaksa listeyi her seferinde taramamak içindir.
public struct TitleIndex: Sendable {
    private let catalog: Catalog
    private let entries: [String: [(year: Int?, item: MediaItem)]]

    /// On binlerce adda birkaç saniye sürebilir, ana iş parçacığında çağrılmamalı.
    public init(_ catalog: Catalog) {
        self.catalog = catalog
        entries = Dictionary(grouping: catalog.sections.flatMap(\.items).map { item in
            let title = ProviderTitle(item.name)
            return (key: title.name.titleKey, year: title.year, item: item)
        }) { $0.key }.mapValues { $0.map { ($0.year, $0.item) } }
    }

    /// Hesaplarda bulunanlar, verilen sırayla. Aynı yapım bir kez döner.
    public func items(for titles: [TitleInfo]) -> [(title: TitleInfo, item: MediaItem)] {
        var seen = Set<String>()
        return titles.compactMap { title in
            for key in [title.name, title.originalName].compactMap({ $0?.titleKey }) where !key.isEmpty {
                let match = entries[key]?.first { entry in
                    guard let year = entry.year, let expected = title.year else { return true }
                    return abs(year - expected) <= 1
                }
                guard let match else { continue }
                let group = catalog.variants(of: match.item).first?.id ?? match.item.id
                return seen.insert(group).inserted ? (title, match.item) : nil
            }
            return nil
        }
    }
}
