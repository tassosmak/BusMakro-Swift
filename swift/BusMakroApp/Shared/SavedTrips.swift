import BusMakroKit
import Foundation

/// A trip you plan often ("Home → Work", "My Location → Gym"): From (nil is wherever you are) and To,
/// kept on the phone. One tap in the trip planner, the side menu, Siri and Shortcuts plans it.
struct SavedTrip: Codable, Hashable, Identifiable {
    struct Place: Codable, Hashable {
        let id: String, name: String, lat: Double, lon: Double
        init(_ p: TripPlanner.Place) { id = p.id; name = p.name; lat = p.lat; lon = p.lon }
        var place: TripPlanner.Place { TripPlanner.Place(id: id, name: name, lat: lat, lon: lon) }
    }

    var id: String = UUID().uuidString
    let from: Place?
    let to: Place

    var fromName: String { from?.name ?? String(localized: "My Location") }
    var title: String { "\(fromName) → \(to.name)" }

    /// The same two ends (whatever the id).
    func same(from f: TripPlanner.Place?, to t: TripPlanner.Place) -> Bool {
        from.map { Self.near($0, f) } ?? (f == nil) && Self.near(to, t)
    }
    private static func near(_ a: Place, _ b: TripPlanner.Place?) -> Bool {
        guard let b else { return false }
        return Geo.distance(a.lat, a.lon, b.lat, b.lon) < 30
    }
}

enum SavedTrips {
    private static var key: String { City.current.key("savedTrips") }

    static func load() -> [SavedTrip] {
        (UserDefaults.standard.data(forKey: key)).flatMap { try? JSONDecoder().decode([SavedTrip].self, from: $0) } ?? []
    }

    static func save(_ trips: [SavedTrip]) {
        if let d = try? JSONEncoder().encode(trips) { UserDefaults.standard.set(d, forKey: key) }
    }
}
