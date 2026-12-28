import Foundation

/// Yol idaresinin kendi adresinden herkese açık verdiği kamera.
public struct TrafficCamera: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// Semt veya şehir. Bilinmiyorsa boştur.
    public let place: String
    public let stream: URL
    public let picture: URL?
}

/// Kameraları anahtarsız açık veriyle yayınlayan bölgeler: Caltrans (Kaliforniya) ve TfL (Londra).
public enum CameraRegion: String, CaseIterable, Identifiable, Sendable {
    case losAngeles = "ABD: Los Angeles"
    case sanFrancisco = "ABD: San Francisco"
    case sanDiego = "ABD: San Diego"
    case orangeCounty = "ABD: Anaheim ve Orange"
    case riverside = "ABD: Riverside ve San Bernardino"
    case sacramento = "ABD: Sacramento"
    case centralCoast = "ABD: Monterey ve Santa Barbara"
    case fresno = "ABD: Fresno ve Bakersfield"
    case stockton = "ABD: Stockton ve Modesto"
    case london = "İngiltere: Londra"

    public var id: Self { self }

    /// Caltrans bölge numarası.
    private var district: Int? {
        switch self {
        case .losAngeles: 7
        case .sanFrancisco: 4
        case .sanDiego: 11
        case .orangeCounty: 12
        case .riverside: 8
        case .sacramento: 3
        case .centralCoast: 5
        case .fresno: 6
        case .stockton: 10
        case .london: nil
        }
    }

    /// Çalışan kameralar, önce yere sonra ada göre alfabetik.
    public func cameras(http: any HTTPFetching) async throws -> [TrafficCamera] {
        let address =
            if let district {
                "https://cwwp2.dot.ca.gov/data/d\(district)/cctv/cctvStatusD\(district < 10 ? "0" : "")\(district).json"
            } else {
                "https://api.tfl.gov.uk/Place/Type/JamCam"
            }
        guard let url = URL(string: address) else { throw SourceError.invalidAddress }
        let data = try await http.data(from: url)
        let found: [TrafficCamera]
        do {
            if district == nil {
                found = try JSONDecoder().decode(LossyList<LondonRecord>.self, from: data).elements.compactMap(\.camera)
            } else {
                found = try JSONDecoder().decode(CaliforniaAnswer.self, from: data).data.elements.compactMap(\.cctv.camera)
            }
        } catch {
            throw SourceError.unexpectedResponse
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }.sorted {
            ($0.place.searchKey, $0.name.searchKey, $0.id) < ($1.place.searchKey, $1.name.searchKey, $1.id)
        }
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
