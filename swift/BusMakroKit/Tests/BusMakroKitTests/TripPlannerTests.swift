import XCTest
@testable import BusMakroKit

final class TripPlannerTests: XCTestCase {
    /// A tiny network: one bus line along a street, stops ~400 m apart.
    private func planner() throws -> TripPlanner {
        let lats = [37.9700, 37.9736, 37.9772, 37.9808, 37.9844, 37.9880]
        var stops: [String: StopIndex.Entry] = [:]
        for (i, lat) in lats.enumerated() {
            stops["\(i + 1)"] = try JSONDecoder().decode(StopIndex.Entry.self, from: Data(#"{"name":"S\#(i + 1)","lat":\#(lat),"lon":23.72,"lines":["100"]}"#.utf8))
        }
        let index = StopIndex(stops: stops, routes: [StopIndex.Route(line: "100", headsign: "S6", stops: ["1", "2", "3", "4", "5", "6"])])
        return TripPlanner(index: index, rail: nil)
    }

    func testNoRideSlowerThanWalking() throws {
        let p = try planner()
        // 150 m away: walking wins, no bus trip may be offered
        let trips = p.plan(from: .init(name: "here", lat: 37.9700, lon: 23.7201), to: .init(name: "there", lat: 37.9713, lon: 23.7201))
        XCTAssertEqual(trips.count, 1)
        XCTAssertTrue(trips[0].rides.isEmpty)
    }

    func testLongTripRides() throws {
        let p = try planner()
        let trips = p.plan(from: .init(name: "here", lat: 37.9700, lon: 23.7201), to: .init(name: "there", lat: 37.9880, lon: 23.7201))
        XCTAssertEqual(trips.first?.rides.first?.line, "100")
        // the ride's stops, both ends included
        XCTAssertEqual(trips.first?.rides.first?.path.first?.id, "1")
        XCTAssertEqual(trips.first?.rides.first?.path.last?.id, "6")
    }

    func testModeFilter() throws {
        let p = try planner()
        let trips = p.plan(from: .init(name: "here", lat: 37.9700, lon: 23.7201), to: .init(name: "there", lat: 37.9880, lon: 23.7201), modes: [.metro])
        XCTAssertTrue(trips.allSatisfy { $0.rides.isEmpty })
    }
}
