import Foundation
import Testing

@testable import StreamCore

struct FilmFeedTests {
    @Test(arguments: [
        ("Siccin 9 I Full Film 4K I Türk Korku Filmi", "Siccin 9"),
        ("Üç Harfliler 2:  Hablis | Full Film 4K | Türk Korku Filmi", "Üç Harfliler 2:  Hablis"),
        ("Meksika Açmazı (Full Film 4K)", "Meksika Açmazı"),
        ("Oflu Hoca'nın Şifresi 2 | Çetin Altay 4K Komedi Filmi İzle", "Oflu Hoca'nın Şifresi 2"),
        ("Öteki Taraf | Özcan Deniz & Meryem Uzerli | Gerilim ve Dram [4K]", "Öteki Taraf"),
        ("Muro: Nalet Olsun İçimdeki İnsan Sevgisine | Full HD Tek Parça", "Muro: Nalet Olsun İçimdeki İnsan Sevgisine"),
        ("Salako | Restorasyonlu 4K (Kemal Sunal, Meral Zeren, İhsan Yüce)", "Salako"),
        ("Ada (Restorasyonlu 4K) - Böyle Kalite Görmediniz | (Türkan Şoray)", "Ada"),
        ("Sensiz Yaşayamam (1977) | Hülya Koçyiğit | Tek Parça Türk Filmi", "Sensiz Yaşayamam"),
    ])
    func recognisesFilms(title: String, name: String) {
        #expect(FilmFeed.isFullFilm(title))
        #expect(FilmFeed.name(in: title) == name)
    }

    @Test(arguments: [
        "ÜÇ HARFLİLER: MÜHÜR - Fragman",
        "SİCCİN 9 | Resmi Fragman - 15 Mayıs 2026'da Sinemalarda",
        "YABANCI DAMAT 106. BÖLÜM | SON BÖLÜM | NEHİR ERDOĞAN - ÖZGÜR ÇEVİK | 4K",
        "En Komik Replikler! 🤣🔥 — Avşar Film Özel",
        "Büyü Zamanı | KÜFFAR",
        "SİCCİN 8 SİNEMADA İZLENİR!",
        "MUCİZE 2 I Oyuncuları Filmi Anlatıyor",
        "Malkoçoğlu Serisi | Full HD",
    ])
    func skipsClips(title: String) {
        #expect(!FilmFeed.isFullFilm(title))
    }

    @Test func readsFeed() throws {
        let feed = """
            <?xml version="1.0" encoding="UTF-8"?>
            <feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns="http://www.w3.org/2005/Atom">
             <title>Kanal</title><published>2020-01-01T00:00:00+00:00</published>
             <entry><yt:videoId>abcDEF_-123</yt:videoId><title>Su &amp; Ateş | 4K Dram Filmi</title>
              <published>2026-12-24T15:00:11+00:00</published></entry>
             <entry><yt:videoId>x');alert(1</yt:videoId><title>Kötü | Film</title>
              <published>2026-12-24T15:00:11+00:00</published></entry>
             <entry><yt:videoId>abcDEF_-124</yt:videoId><title>Fragman</title>
              <published>2026-12-24T15:00:11+00:00</published></entry>
            </feed>
            """
        let films = FilmFeed.films(in: Data(feed.utf8))
        #expect(films.map(\.id) == ["abcDEF_-123"])
        #expect(films.first?.title == "Su & Ateş")
        #expect(films.first?.published == Date(timeIntervalSince1970: 1_798_124_411))
    }
}

@Test func filmBaglantisiYalnizcaVideoKimligiKabulEder() throws {
    #expect(FilmFeed.filmID(in: try #require(URL(string: "olcstream://izle/p-B7KNcLdQM"))) == "p-B7KNcLdQM")
    #expect(FilmFeed.filmID(in: try #require(URL(string: "olcstream://izle/kisa"))) == nil)
    #expect(FilmFeed.filmID(in: try #require(URL(string: "olcstream://sayfa/p-B7KNcLdQM"))) == nil)
}
