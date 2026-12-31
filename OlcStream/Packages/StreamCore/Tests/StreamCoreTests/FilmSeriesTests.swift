import Foundation
import Testing

@testable import StreamCore

@Suite struct FilmSeriesTests {
    private func shows(_ names: String...) -> [FilmSeries] {
        FilmSeries.all(in: names.enumerated().map { MediaItem(id: "\($0.offset)", kind: .series, name: $0.element, categoryID: "1") })
    }

    @Test func groupsShowsOfTheSameWorld() {
        #expect(shows("CSI: Miami", "CSI: NY (2004)", "TR | CSI: Miami", "Dexter").map(\.title) == ["CSI"])
        #expect(shows("Better Call Saul", "Breaking Bad (2008)").first?.films.count == 2)
        #expect(shows("9-1-1", "9-1-1: Lone Star").first?.films.count == 2)
        #expect(shows("Dexter", "Dexter's Laboratory").isEmpty)
        #expect(shows("Netflix: Dark", "Netflix: Ozark").isEmpty)
        #expect(shows("Arka Sokaklar", "Arka Sokaklar 4K", "The Office (US)", "The Office (UK)").isEmpty)
    }

    @Test func countsAFilmOnceAcrossAccounts() {
        let found = series(
            "Orumcek Adam", "Örümcek Adam (2002)", "Orumcek Adam 2 | 2004 | TR-EN", "Örümcek Adam 2: Doktor Ahtapot (2004)",
            "Orumcek Adam 2", "Örümcek Adam 3 (2007)", "ÖRÜMCEK ADAM 3 | 2007 | TR")
        #expect(found.map(\.title) == ["Örümcek Adam"])
        #expect(found.first?.films.map(\.id) == ["0", "3", "5"])
        #expect(series("Testere (2004)", "Testere (2023)", "Testere 2").first?.films.count == 3)
        #expect(series("Açlık Oyunları 3: Alaycı Kuş Bölüm 1", "Açlık Oyunları 3: Alaycı Kuş Bölüm 2").first?.films.count == 2)
    }

    private func series(_ names: String...) -> [FilmSeries] {
        FilmSeries.all(in: names.enumerated().map { MediaItem(id: "\($0.offset)", kind: .movie, name: $0.element, categoryID: "1") })
    }

    @Test func groupsNumberedFilmsInOrder() {
        let found = series("Recep İvedik 3", "TR: Recep İvedik", "Recep İvedik 2 (2009) 1080p", "Başka Film")
        #expect(found.map(\.title) == ["Recep İvedik"])
        #expect(found.first?.films.map(\.id) == ["1", "2", "0"])
    }

    @Test func understandsRomanNumbersPartsAndSubtitles() {
        #expect(series("Rocky", "Rocky II", "Rocky IV").first?.films.count == 3)
        #expect(series("Kill Bill Vol. 1", "Kill Bill Vol. 2").first?.title == "Kill Bill")
        #expect(series("Dune: Bölüm İki", "Dune").first?.films.map(\.id) == ["1", "0"])
        #expect(series("Avatar: Suyun Yolu", "Avatar").first?.films.count == 2)
        #expect(series("Testere 3 Kapan", "Testere 2").first?.films.map(\.id) == ["1", "0"])
    }

    @Test func knowsSeriesWithoutNumbers() {
        let found = series("Harry Potter ve Sırlar Odası (2002)", "Harry Potter ve Felsefe Taşı (2001)")
        #expect(found.map(\.title) == ["Harry Potter"])
        #expect(found.first?.films.map(\.id) == ["1", "0"])
    }

    @Test func leavesUnrelatedFilmsAlone() {
        #expect(series("Dune (1984)", "Dune (2021)").isEmpty)
        #expect(series("Recep İvedik 2", "Recep İvedik 2 4K").isEmpty)
        #expect(series("12 Kızgın Adam", "1917", "Malcolm X", "Apollo 13").isEmpty)
        #expect(series("TR: Ayla", "TR: Babam ve Oğlum").isEmpty)
    }

    @Test func ignoresLabelsSharedByManyFilms() {
        let films = (0..<60).map { MediaItem(id: "\($0)", kind: .movie, name: "Kanal: Film adı \($0)", categoryID: "1") }
        #expect(FilmSeries.all(in: films).isEmpty)
    }
}
