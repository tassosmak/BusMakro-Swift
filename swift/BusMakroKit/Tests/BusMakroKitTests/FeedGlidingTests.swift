import Foundation
import Testing
@testable import BusMakroKit

/// Feed gliding: a new fix eases the marker over instead of jumping, and a bus at its terminus waits.
@Suite(.serialized) struct FeedGlidingTests {
    /// A bus heading north on a straight 2 km road at 10 m/s, its fix `age` seconds old.
    func bus(age: Double, terminus: Bool = false) throws -> Vehicle {
        let path = (0...20).map { [37.9 + Double($0) * 0.0009, 23.7] }  // ~100 m apart
        let json: [String: Any] = ["id": "1", "lat": 37.9, "lon": 23.7, "speed": 10.0, "path": path,
                                   "position_at": Date().timeIntervalSince1970 - age, "at_terminus": terminus]
        return try JSONDecoder().decode(Vehicle.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func correctionFadesOut() throws {
        Movement.feedGliding = true; defer { Movement.feedGliding = false }
        let v = try bus(age: 0), r = Movement.route(for: v)!, now = Date()
        // the marker was 200 m further on when this fix came in
        let drawn = Movement.point(r, at: 200)
        let off = Movement.offset(drawn: drawn, for: v, on: r, now: now)
        #expect(abs(off - 200) < 5)
        let at0 = Movement.along(r, Movement.eased(v, route: r, offset: off, since: now, now: now)).d
        #expect(abs(at0 - 200) < 5)  // no jump at the moment of the fix
        let later = Movement.along(r, Movement.eased(v, route: r, offset: off, since: now, now: now + 30)).d
        #expect(abs(later - Movement.travelled(r, Movement.driving(30))) < 5)  // caught up with the fix
    }

    @Test func farMarkerIsNotEased() throws {
        let v = try bus(age: 0), r = Movement.route(for: v)!
        #expect(Movement.offset(drawn: Movement.point(r, at: 1500), for: v, on: r) == 0)
    }

    @Test func terminusStaysPut() throws {
        Movement.feedGliding = true; defer { Movement.feedGliding = false }
        let v = try bus(age: 60, terminus: true), r = Movement.route(for: v)
        let p = Movement.eased(v, route: r, offset: 0, since: Date())
        #expect(abs(p.0 - 37.9) < 1e-6)
    }
}

/// The Live Activity's "next stop": ahead of the bus on its own route, never one behind it.
struct NextStopTests {
    // a straight road north, stops every ~330 m
    let shape = (0...12).map { [37.95 + Double($0) * 0.001, 23.70] }
    let stops: [(id: String, lat: Double, lon: Double)] = (0...4).map { ("S\($0)", 37.95 + Double($0) * 0.003, 23.70) }

    @Test func theOneAhead() {
        // between S1 (37.953) and S2 (37.956): S2, not S1 though S1 is nearer
        #expect(Movement.nextStop(shape, stops: stops, target: "S4", bus: (37.9538, 23.70)) == "S2")
    }

    @Test func notPastTheTarget() {
        #expect(Movement.nextStop(shape, stops: stops, target: "S2", bus: (37.9565, 23.70)) == nil)
    }

    @Test func offTheRoute() {
        #expect(Movement.nextStop(shape, stops: stops, target: "S4", bus: (37.9538, 23.72)) == nil)
    }
}
