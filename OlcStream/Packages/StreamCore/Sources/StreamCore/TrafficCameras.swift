import Foundation

/// Yol idaresinin kendi adresinden herkese açık verdiği kamera.
public struct TrafficCamera: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    /// Semt veya şehir. Bilinmiyorsa boştur.
    public let place: String
    /// Boşsa kamera yalnızca sık yenilenen fotoğraf (`picture`) verir.
    public let stream: URL?
    public let picture: URL?
    /// Kameranın listesi. Ülkesi ve bölgesi buradan okunur.
    public internal(set) var region: CameraRegion?

    /// Yayının şu an gerçekten görüntü verip vermediği. Listelerde "çalışıyor" yazan birçok kamera kapalıdır.
    /// Yalnızca HLS yayınlar sınanır, video dosyası ve fotoğraf açık sayılır.
    public func isOnAir(http: any HTTPFetching, timeout: Duration = .seconds(10)) async -> Bool {
        guard let stream, stream.pathExtension == "m3u8" else { return true }
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask { await Self.hasSegments(stream, http: http) }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            defer { group.cancelAll() }
            return await group.next() ?? false
        }
    }

    private static func hasSegments(_ playlist: URL, http: any HTTPFetching, depth: Int = 0) async -> Bool {
        guard depth < 3, let data = try? await http.data(from: playlist) else { return false }
        let text = String(decoding: data, as: UTF8.self)
        guard text.hasPrefix("#EXTM3U"),
            let entry = text.split(whereSeparator: \.isNewline).last(where: { !$0.hasPrefix("#") })
        else { return false }
        // Ana liste, görüntü parçalarını gösteren alt listeye yönlendirir.
        guard text.contains("#EXT-X-STREAM-INF"), let next = URL(string: String(entry), relativeTo: playlist) else {
            return true
        }
        return await hasSegments(next, http: http, depth: depth + 1)
    }
}

/// Kameralarını anahtarsız açık veriyle yayınlayan bölgeler.
/// Görüntüsü en net olan bölge başta durur (28 Aralık 2026 ölçümü: Delaware 1280x720, Londra 352x288).
public enum CameraRegion: String, CaseIterable, Identifiable, Codable, Sendable {
    case turkey = "Türkiye: şehir manzaraları"
    case delaware = "ABD: Delaware"
    case losAngeles = "ABD: Los Angeles"
    case orangeCounty = "ABD: Anaheim ve Orange"
    case sanDiego = "ABD: San Diego"
    case sacramento = "ABD: Sacramento"
    case sanFrancisco = "ABD: San Francisco"
    case riverside = "ABD: Riverside ve San Bernardino"
    case centralCoast = "ABD: Monterey ve Santa Barbara"
    case fresno = "ABD: Fresno ve Bakersfield"
    case stockton = "ABD: Stockton ve Modesto"
    case newZealand = "Yeni Zelanda"
    case iceland = "İzlanda"
    case iowa = "ABD: Iowa"
    case london = "İngiltere: Londra"
    case hongKong = "Hong Kong"

    public var id: Self { self }

    /// "ABD: Delaware" için "ABD".
    public var country: String { String(rawValue.prefix { $0 != ":" }) }

    /// "ABD: Delaware" için "Delaware". Bütün ülkeyi kapsayan listede `nil`.
    public var area: String? {
        guard self != .turkey, let mark = rawValue.range(of: ": ") else { return nil }
        return String(rawValue[mark.upperBound...])
    }

    /// Verinin adresi ve onu okuyan biçim.
    private var source: (address: String, read: @Sendable (Data) throws -> [TrafficCamera])? {
        switch self {
        case .turkey: nil
        case .losAngeles: Self.california(7)
        case .sanFrancisco: Self.california(4)
        case .sanDiego: Self.california(11)
        case .orangeCounty: Self.california(12)
        case .riverside: Self.california(8)
        case .sacramento: Self.california(3)
        case .centralCoast: Self.california(5)
        case .fresno: Self.california(6)
        case .stockton: Self.california(10)
        case .delaware:
            (
                "https://tmc.deldot.gov/json/videocamera.json",
                { try JSONDecoder().decode(DelawareAnswer.self, from: $0).videoCameras.elements.compactMap(\.camera) }
            )
        case .iowa:
            (
                "https://services.arcgis.com/8lRhdTsQyJpO52F1/arcgis/rest/services/Traffic_Cameras_View/FeatureServer/0/query?where=1%3D1&outFields=ImageName,ImageURL,VideoURL,REGION&returnGeometry=false&f=json&resultRecordCount=2000",
                { try JSONDecoder().decode(IowaAnswer.self, from: $0).features.elements.compactMap(\.attributes.camera) }
            )
        case .hongKong:
            ("https://static.data.gov.hk/td/traffic-snapshot-images/code/Traffic_Camera_Locations_En.xml", readHongKong)
        case .london:
            (
                "https://api.tfl.gov.uk/Place/Type/JamCam",
                { try JSONDecoder().decode(LossyList<LondonRecord>.self, from: $0).elements.compactMap(\.camera) }
            )
        case .iceland:
            (
                "https://gagnaveita.vegagerdin.is/api/vefmyndavelar2014_1",
                { try JSONDecoder().decode(LossyList<IcelandRecord>.self, from: $0).elements.compactMap(\.camera) }
            )
        case .newZealand:
            (
                "https://trafficnz.info/service/traffic/rest/4/cameras/all?_type=json",
                { try JSONDecoder().decode(NewZealandAnswer.self, from: $0).response.camera.elements.compactMap(\.camera) }
            )
        }
    }

    /// Belediyelerin kendi sitesinde herkese açık yayınladığı uzak manzaralar. KVKK'nın 23 Haziran 2026 duyurusu
    /// nedeniyle yüz veya plaka seçilebilen meydan, kavşak ve çarşı kameraları buraya alınmaz.
    /// `place` ilin adıdır.
    public static let turkishViews: [TrafficCamera] = [
        ("Kale", "Kahramanmaraş", "https://camstream.kahramanmaras.bel.tr/live/kale.stream/playlist.m3u8"),
        ("Malik Ejder Türbesi", "Kahramanmaraş", "https://camstream.kahramanmaras.bel.tr/live/malik-ejder.stream/playlist.m3u8"),
        ("Şehir merkezi", "Kahramanmaraş", "https://camstream.kahramanmaras.bel.tr/live/belediye.stream/playlist.m3u8"),
        ("Dulkadiroğlu", "Kahramanmaraş", "https://camstream.kahramanmaras.bel.tr/live/pekeller.stream/playlist.m3u8"),
        ("Teras", "Kahramanmaraş", "https://camstream.kahramanmaras.bel.tr/live/terasdogu.stream/playlist.m3u8"),
        ("Yedikuyular Kayak Merkezi", "Kahramanmaraş", "https://camstream.kahramanmaras.bel.tr/live/yedikuyular.stream/playlist.m3u8"),
        ("Yedikuyular Kayak Merkezi, zirve", "Kahramanmaraş", "https://camstream.kahramanmaras.bel.tr/live/yedikuyularzirve.stream/playlist.m3u8"),
        ("Şehir manzarası", "Kastamonu", "https://kamera.kastamonu.bel.tr/hls/toklu.m3u8"),
        ("Boztepe Seyir Terası", "Ordu", "https://broadcast.orbel.com.tr/memfs/59d4b594-5ee3-491f-ba48-3a6576f4a836.m3u8"),
    ].map { TrafficCamera(id: $0.2, name: $0.0, place: $0.1, stream: URL(string: $0.2), picture: nil, region: .turkey) }

    private static func california(_ district: Int) -> (String, @Sendable (Data) throws -> [TrafficCamera]) {
        (
            "https://cwwp2.dot.ca.gov/data/d\(district)/cctv/cctvStatusD\(district < 10 ? "0" : "")\(district).json",
            { try JSONDecoder().decode(CaliforniaAnswer.self, from: $0).data.elements.compactMap(\.cctv.camera) }
        )
    }

    /// Çalışan kameralar, önce yere sonra ada göre alfabetik.
    public func cameras(http: any HTTPFetching) async throws -> [TrafficCamera] {
        guard let source else { return Self.turkishViews }
        guard let url = URL(string: source.address) else { throw SourceError.invalidAddress }
        let data = try await http.data(from: url)
        guard let found = try? source.read(data) else { throw SourceError.unexpectedResponse }
        var seen = Set<String>()
        var cameras = found.filter { seen.insert($0.id).inserted }.sorted {
            ($0.place.searchKey, $0.name.searchKey, $0.id) < ($1.place.searchKey, $1.name.searchKey, $1.id)
        }
        for index in cameras.indices { cameras[index].region = self }
        return cameras
    }
}

private struct DelawareAnswer: Decodable {
    struct Record: Decodable {
        struct Addresses: Decodable { let m3u8s: String }
        let title: String
        let county: String?
        let enabled: Bool
        let status: String
        let urls: Addresses

        var camera: TrafficCamera? {
            guard enabled, status == "Active", let stream = URL(string: urls.m3u8s) else { return nil }
            return TrafficCamera(id: urls.m3u8s, name: title, place: county ?? "", stream: stream, picture: nil)
        }
    }
    let videoCameras: LossyList<Record>
}

private struct IowaAnswer: Decodable {
    struct Feature: Decodable { let attributes: Record }
    struct Record: Decodable {
        let ImageName: String
        let ImageURL: String?
        let VideoURL: String?
        let REGION: String?

        var camera: TrafficCamera? {
            guard let address = VideoURL, let stream = URL(string: address), stream.scheme == "https" else { return nil }
            return TrafficCamera(
                id: address, name: ImageName, place: REGION ?? "", stream: stream,
                picture: ImageURL.flatMap(URL.init(string:)))
        }
    }
    let features: LossyList<Feature>
}

private struct IcelandRecord: Decodable {
    let Myndavel: String
    let Skyring: String?
    let Slod: String

    var camera: TrafficCamera? {
        guard let picture = URL(string: Slod), picture.scheme == "https" else { return nil }
        let view = Skyring ?? ""
        return TrafficCamera(id: Slod, name: view.isEmpty ? Myndavel : view, place: Myndavel, stream: nil, picture: picture)
    }
}

private struct NewZealandAnswer: Decodable {
    struct Response: Decodable { let camera: LossyList<Record> }
    struct Record: Decodable {
        struct Region: Decodable { let name: String }
        let name: String
        let direction: String?
        let imageUrl: String
        let offline: Bool
        let underMaintenance: Bool
        let region: Region?

        var camera: TrafficCamera? {
            guard !offline, !underMaintenance, let picture = URL(string: "https://trafficnz.info" + imageUrl) else {
                return nil
            }
            let title = [name.trimmingCharacters(in: .whitespaces), direction ?? ""].filter { !$0.isEmpty }
            return TrafficCamera(
                id: imageUrl, name: title.joined(separator: ", "), place: region?.name ?? "", stream: nil, picture: picture)
        }
    }
    let response: Response
}

/// Hong Kong listesi XML'dir: her `<image>` içinde `<district>`, `<description>` ve `<url>` bulunur.
@Sendable private func readHongKong(_ data: Data) throws -> [TrafficCamera] {
    let text = String(decoding: data, as: UTF8.self)
    guard text.contains("<image-list>") else { throw SourceError.unexpectedResponse }
    return text.components(separatedBy: "<image>").dropFirst().compactMap { record in
        func value(_ tag: String) -> String? {
            guard let start = record.range(of: "<\(tag)>"),
                let end = record.range(of: "</\(tag)>", range: start.upperBound..<record.endIndex)
            else { return nil }
            return record[start.upperBound..<end.lowerBound].replacingOccurrences(of: "&amp;", with: "&")
        }
        guard let address = value("url"), let picture = URL(string: address), let description = value("description") else {
            return nil
        }
        // "Aberdeen Praya Road near Fish Market [H429F]"
        let name = description.replacingOccurrences(of: #"\s*\[[^\]]*\]$"#, with: "", options: .regularExpression)
        return TrafficCamera(id: address, name: name, place: value("district") ?? "", stream: nil, picture: picture)
    }
}

private struct CaliforniaAnswer: Decodable {
    struct Entry: Decodable { let cctv: CaliforniaRecord }
    let data: LossyList<Entry>
}

private struct CaliforniaRecord: Decodable {
    struct Location: Decodable {
        let locationName: String
        let nearbyPlace: String?
    }
    struct Images: Decodable {
        struct Still: Decodable { let currentImageURL: String? }
        let streamingVideoURL: String?
        let `static`: Still?
    }
    let location: Location
    let inService: String
    let imageData: Images

    var camera: TrafficCamera? {
        // Yalnızca fotoğraf veren kameralarda yayın adresi boştur.
        guard inService == "true", let address = imageData.streamingVideoURL, let stream = URL(string: address),
            stream.scheme == "https"
        else { return nil }
        // "I-110 : (196) Avenue 26 Off Ramp" → "I-110: Avenue 26 Off Ramp"
        let name = location.locationName
            .replacingOccurrences(of: #"\([^)]*\)\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: " : ", with: ": ")
            .trimmingCharacters(in: .whitespaces)
        return TrafficCamera(
            id: address, name: name.isEmpty ? location.locationName : name, place: location.nearbyPlace ?? "",
            stream: stream, picture: imageData.static?.currentImageURL.flatMap(URL.init(string:)))
    }
}

private struct LondonRecord: Decodable {
    struct Property: Decodable {
        let key: String
        let value: String
    }
    let id: String
    let commonName: String
    let additionalProperties: [Property]

    var camera: TrafficCamera? {
        let values = Dictionary(additionalProperties.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        guard values["available"] == "true", let stream = values["videoUrl"].flatMap(URL.init(string:)) else { return nil }
        return TrafficCamera(
            id: id, name: commonName, place: "", stream: stream, picture: values["imageUrl"].flatMap(URL.init(string:)))
    }
}
