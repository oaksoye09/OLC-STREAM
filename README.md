# OLC STREAM

Geliştiren: 01cay

Kendi Xtream hesaplarındaki canlı yayın, film ve dizileri izlemek için kişisel iPhone uygulaması. App Store'da yayımlanmaz. Telifsiz sinema arşivi dışında hiçbir kanal, sunucu veya hesap içermez.

## Özellikler

- Birden fazla Xtream hesabı, ek olarak M3U bağlantısı veya dosyası. Aynı adlı kategoriler birleşir, her içerikte geldiği hesabın adı yazar.
- Plex hesabı: giriş Plex'in kendi sayfasında yapılır, erişebildiğin sunuculardaki film ve diziler diğerleriyle birleşir. Ev dışından izlemek için Plex, Plex Pass veya Remote Watch Pass ister.
- Kanallar alfabetik sıralanır. Birden fazla hesapta bulunan kanal listede bir kez görünür, hangi hesaptan ve kalitede oynayacağı oynatıcıda seçilir, açılmazsa sıradaki denenir.
- Aynı kanal birden fazla hesapta varsa en iyi çalışanı açılır. Yayın takılırsa kendiliğinden diğerine geçilir, elle seçilen yayın değiştirilmez.
- Sağ üstteki hesap menüsünden istenen hesaplar listelerden gizlenir. Hesap silinmez.
- Kanala, filme veya kameraya basılı tutunca sessiz ön izleme açılır.
- Canlı yayının köşesinde saat ve bulunulan yerin havası durur, ikisi ayrı ayrı kapatılır. Hava Open-Meteo (ücretsiz sürümü ticari olmayan kullanım içindir), MET Norway ve kullanıcının kendi anahtarıyla OpenWeather'dan gelir. Dinamik seçenek hepsine sorup ortadaki değeri alır. Konum yaklaşık on kilometreye yuvarlanarak gönderilir.
- "Sırala" düğmesiyle türler ve kategoriler sürüklenerek ya da tek dokunuşla en üste, en alta taşınır. Sıra telefonda saklanır ve yedeğe girer.
- Eklentiler: Stremio biçimindeki bir eklentinin adresi eklenir, listeleri diğer içerikle aynı kategorilerde birleşir. Eklenti hem içerik listesini hem yayını kendisi vermelidir. Torrent ve özel başlık isteyen yayınlar açılmaz. Uygulama yalnızca aşağıdaki telifsiz arşivle gelir.
- "Telifsiz sinema": Internet Archive'daki eski filmler, [Archive Watch](https://archivewatch.org/)'ın herkese açık Xtream adresinden gelir. Archive Watch'ın listesinde telifi süren filmler de bulunduğu için yalnızca ABD'de telif süresi yaşından dolayı dolmuş filmler ve telifsiz olduğu tek tek bilinenler (`PublicDomainCinema.swift`) gösterilir. Eklentiler ekranından kapatılır veya silinir.
- Kategori, arama, favoriler, son izlenenler ve yayın akışı.
- Canlıda yukarı/aşağı kaydırarak veya alttaki listeden kanal geçişi, tek dokunuşla son kanala dönüş, tam ekran ve küçük pencere.
- Listeler telefonda saklanır, açılışta ve aşağı çekince yenilenir.
- Canlı kanallar ana kategorilerde (Ulusal, Spor, Haber…), film ve diziler türlerde toplanır. Tür yalnızca hesabın verdiği bilgiden veya kategori adından okunur.
- "Keşfet" sekmesi ücretsiz yayınları uygulamanın içinde, YouTube'un kendi gömülü oynatıcısıyla açar: ulusal, haber, spor ve yerel kanallar, 7/24 diziler, yapımcıların resmi kanallarındaki tam filmler, Türkiye'den ve diğer ülkelerden herkese açık kameralar. Resmi YouTube yayını olmayan birkaç kanal kendi sitesinde açılır. Kaliforniya (Caltrans), Delaware (DelDOT), Iowa (Iowa DOT), Londra (TfL), Hong Kong (data.gov.hk), İzlanda (Vegagerðin), Türkiye'den uzak şehir manzaraları (Kahramanmaraş, Kastamonu ve Ordu belediyeleri) ve Yeni Zelanda (NZTA) yol kameraları kendi açık adreslerinden açılır. Powered by TfL Open Data. Belediyelerin şehir kamerası sayfaları ve seçtiğin platformların (Netflix, tabii, Exxen…) resmi siteleri uygulama içi Safari'de açılır.
- "Ana sayfa": kayan afişler, izlemeye devam et, hesaplara yeni eklenenler ve popüler, türe göre film ve dizi sıraları. Bilgi Stremio'nun açık kataloğu Cinemeta'dan gelir. İsteğe bağlı TMDB anahtarıyla Türkçe afişler, yerli yapımlar ve konular eklenir. İçerik yalnızca kullanıcının hesaplarındaysa oynar.
- Film ve bölümler kaldığı yerden açılır, sonraki bölüm kendiliğinden başlar. Kitaplık'ta favoriler ve izlenenler, Takvim'de takip edilen dizilerin yeni bölümleri durur.
- Stalker portalı: sunucu ve MAC adresiyle eklenir. Portal filmleri küçük sayfalarla verdiği için her kategoriden en yeni beş sayfa listelenir.
- DNS seçimi (DNS over HTTPS) uygulamanın kendi bağlantılarında geçerlidir. AVPlayer yayınları telefonun kendi DNS'iyle açabilir.
- Aynı kanal birden çok hesapta varsa ilk açılışta hepsine aynı anda sorulur, ilk yanıt veren açılır. Sonraki açılışlarda ölçülen hız ve takılmalar kullanılır.
- Radyo: hesaptaki radyo kategorileri, ayrıca Radio Browser'dan Türkiye ve dünya radyoları. Kilit ekranından denetlenir.
- "Altyazı bul" OpenSubtitles'ta arar, altyazı ileri geri kaydırılabilir.
- Bildirimler telefonun kendisinde hazırlanır: beklenen film hesaba gelince, sevilen türe film eklenince, yeni bölüm çıkınca ve program başlarken.
- Widget'lar: "Yeni filmler" ve "Kısayollar". Simgeye basılı tutunca açılan menünün sırası Ayarlar'dan değiştirilir.
- Açılış animasyonunda pencerenin dışındaki hava gerçek havaya, bilinmiyorsa mevsime uyar. Ayarlar'dan kapatılır.
- Hesaplar, favoriler, izleme geçmişi ve ayarlar parolayla şifrelenip Dosyalar üzerinden (örneğin iCloud Drive) yedeklenir. İstenirse seçilen dosya uygulamadan çıkarken kendiliğinden yenilenir.

## Bilinen sınırlar

- Önce iPhone'un yerleşik oynatıcısı denenir. Açamadığı yayınlar (HEVC taşıyan MPEG-TS, MKV, AVI…) gömülü VLC'ye, o da açamazsa KSPlayer ve MDK'ye geçer. Oynatıcı elle de seçilebilir.
- VLCKit 4.0'ın deneme sürümü (LGPL 2.1, VideoLAN'ın resmi paketi), KSPlayer 2.3.4 ve FFmpegKit 6.1.5 (FFmpeg, GPL 3) kullanılır. MDK 0.40.1 yalnızca ticari olmayan kullanımda ücretsizdir. IPA'yı büyütürler.
- VLCKit kendi FFmpeg'ini dışarı açar. FFmpegKit kitaplıkları bağlama sırasında VLCKit'ten önce gelmezse KSPlayer yanlış sürüme bağlanıp kapanır. GPL parçalar ve MDK App Store sürümünde çıkarılmalıdır.
- Sunucuların çoğu yalnızca `http` sunduğu için şifresiz bağlantıya izin verilir. Adres `http` ile başlıyorsa parola ağda şifresiz gider.
- "Ücretsiz canlı TV" yalnızca yayıncının kendi alan adından şifresiz ve anahtarsız verdiği yayınlardır (`App/OpenChannels.swift`). Coğrafi engel veya anahtar aşılmaz.
- YouTube yayınlarının listesi uygulamayla gelir (`App/ucretsiz-canli.json`). Bir yayının adresi değişirse kanalın o anki yayını denenir, o da olmazsa kendi sayfası uygulama içi tarayıcıda açılır.
- "Yeni eklenenler", yirmi sekiz resmi yayıncı kanalının herkese açık RSS akışından okunur. Akış süre vermediği için tam filmler başlıktan ayırt edilir. Yeni kanal ve kameralar kendiliğinden bulunmaz, uygulama güncellemesiyle gelir.

## Kurulum dosyası

`OLCStream/` altında bir değişiklik gönderilince GitHub Actions imzasız `OLC-STREAM.ipa` ve widget'ları çıkarılmış `OLC-STREAM-widgetsiz.ipa` üretir. Dosya Feather gibi bir araçla kendi sertifikanla imzalanıp kurulur. Özel yetki gerektirmez. Widget'lı dosya imzalanamazsa widget'sız olan kurulur.

## Geliştirme

`OLCStream/OLCStream.xcodeproj` dosyasını aç. Xcode 26 (Swift 6.2) ve iOS 17 veya üstü.

- `OLCStream/App/`: ekranlar, oynatıcı, saklama
- `OLCStream/Packages/StreamCore/`: Xtream istemcisi, M3U okuyucusu, birleştirme ve arama. Linux'ta da çalışır: `swift test --package-path OLCStream/Packages/StreamCore`

Hata ayıklama sürümü hazır içerikle açılabilir: `xcrun simctl launch booted com.oaksoye09.OlcPlayer -ekran canli`
