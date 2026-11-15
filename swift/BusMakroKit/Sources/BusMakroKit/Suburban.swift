import Foundation

/// A Hellenic Train train on the move, as athens-transit-rt reports it (`/v1/rail/suburban/vehicles`):
/// the suburban railway (Proastiakos) and the long-distance trains, from Hellenic Train's own tracker.
public struct SuburbanTrain: Identifiable, Hashable, Sendable, Decodable {
    public var id: String { train }
    public let train: String
    public let corridor: String?     // "PIRAIR", "KIATO", "CHALKIDA", "E85"…
    public let service: String?      // "Suburban", "Regional", "InterCity"
    public let lat: Double
    public let lon: Double
    public let course: Double?
    public let speedKmh: Double?
    public let delayMin: Int?
    public let from: String?
    public let to: String?
    public let nextStation: String?
    public let positionAt: Date?

    enum CodingKeys: String, CodingKey {
        case train, corridor, service, lat, lon, course, from, to
        case speedKmh = "speed_kmh", delayMin = "delay_min", nextStation = "next_station", positionAt = "position_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        train = try c.decode(String.self, forKey: .train)
        corridor = try c.decodeIfPresent(String.self, forKey: .corridor)
        service = try c.decodeIfPresent(String.self, forKey: .service)
        lat = try c.decode(Double.self, forKey: .lat)
        lon = try c.decode(Double.self, forKey: .lon)
        course = try c.decodeIfPresent(Double.self, forKey: .course)
        speedKmh = try c.decodeIfPresent(Double.self, forKey: .speedKmh)
        delayMin = try c.decodeIfPresent(Int.self, forKey: .delayMin)
        from = try c.decodeIfPresent(String.self, forKey: .from)
        to = try c.decodeIfPresent(String.self, forKey: .to)
        nextStation = try c.decodeIfPresent(String.self, forKey: .nextStation)
        positionAt = try c.decodeIfPresent(Double.self, forKey: .positionAt).map { Date(timeIntervalSince1970: $0) }
    }

    /// A suburban train (the rest are regional and long-distance).
    public var isSuburban: Bool { service == "Suburban" }
}

extension TransitClient {
    /// Every Hellenic Train train with a position now (Athens's feed only).
    public func suburbanTrains() async throws -> [SuburbanTrain] {
        struct Answer: Decodable { let trains: [SuburbanTrain] }
        return try await get(City.athens.liveBase.appendingPathComponent("v1/rail/suburban/vehicles"), as: Answer.self).trains
    }
}
