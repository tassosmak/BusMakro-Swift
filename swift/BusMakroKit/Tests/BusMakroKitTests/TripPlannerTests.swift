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

    /// A metro whose station ids aren't Athens's "R…" (Thessaloniki's "TH…"), and with no timetable:
    /// a station a little beyond the walk to a bus stop still counts, and the metro is planned.
    func testMetroWithOtherIDs() throws {
        let json = ##"{"lines":[{"id":"M1","name":"M1","name_en":"M1","kind":"metro","color":"#D62B30","dirs":[{"d":"0","to":"B","stations":["TH01","TH02"]},{"d":"1","to":"A","stations":["TH02","TH01"]}]}],"stations":{"TH01":{"name":"A","name_en":"A","lat":40.6000,"lon":22.9500,"lines":["M1"]},"TH02":{"name":"B","name_en":"B","lat":40.6400,"lon":22.9500,"lines":["M1"]}},"departures":{},"headways":{"TH01":3,"TH02":3}}"##
        let rail = try Rail.load(Data(json.utf8))
        XCTAssertTrue(rail.frequencyOnly)
        let p = TripPlanner(index: StopIndex(stops: [:]), rail: rail)
        // 900 m from station A (beyond the 750 m walk to a bus stop), to right by station B
        let trips = p.plan(from: .init(name: "here", lat: 40.5919, lon: 22.9500), to: .init(name: "there", lat: 40.6401, lon: 22.9500))
        XCTAssertEqual(trips.first?.rides.first?.line, "M1")
    }
}
