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

    /// Two lines sharing the street: the same ride on the other one (Flow); a line that doesn't reach
    /// the stop you get off at, or goes the other way, doesn't count.
    func testSameRide() throws {
        let lats = [37.9700, 37.9736, 37.9772, 37.9808]
        var stops: [String: StopIndex.Entry] = [:]
        for (i, lat) in lats.enumerated() {
            stops["\(i + 1)"] = try JSONDecoder().decode(StopIndex.Entry.self, from: Data(#"{"name":"S\#(i + 1)","lat":\#(lat),"lon":23.72,"lines":["100","200","300"]}"#.utf8))
        }
        let index = StopIndex(stops: stops, routes: [
            StopIndex.Route(line: "100", headsign: "S4", stops: ["1", "2", "3", "4"]),
            StopIndex.Route(line: "200", headsign: "S4", stops: ["2", "3", "4"]),
            StopIndex.Route(line: "300", headsign: "S1", stops: ["4", "3", "2", "1"]),
        ])
        let p = TripPlanner(index: index, rail: nil)
        XCTAssertEqual(p.sameRide(from: "2", to: "4", except: "100"), ["200"])
        XCTAssertEqual(p.sameRide(from: "1", to: "4", except: "100"), [])
    }

    /// Missed at the first stop: caught further along, at the first stop you can walk to in time.
    func testIntercept() throws {
        let p = try planner()
        let me = TripPlanner.Place(name: "here", lat: 37.9736, lon: 23.7201)  // next to stop 2
        // the bus is at stop 1 in 1 min (you're 400 m away): you can be at stop 2 before it
        let c = p.intercept(line: "100", at: "1", busMinutes: 1, from: me)
        XCTAssertEqual(c?.stop.id, "2")
        XCTAssertNotNil(c.map { $0.walk + 1 <= $0.bus })
        XCTAssertNil(p.intercept(line: "999", at: "1", busMinutes: 1, from: me))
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

    /// A bus to a metro line, then a change to another metro line: two changes, found even though a
    /// slower one-change trip (the bus alone, then a long walk) exists.
    func testTwoChangesWithMetro() throws {
        let json = ##"{"lines":[{"id":"M1","name":"M1","name_en":"M1","kind":"metro","color":"#00A651","dirs":[{"d":"0","to":"C","stations":["R1","R2","R3"]},{"d":"1","to":"A","stations":["R3","R2","R1"]}]},{"id":"M2","name":"M2","name_en":"M2","kind":"metro","color":"#E2231A","dirs":[{"d":"0","to":"E","stations":["R3","R4","R5"]},{"d":"1","to":"C","stations":["R5","R4","R3"]}]}],"stations":{"R1":{"name":"A","name_en":"A","lat":37.9800,"lon":23.7300,"lines":["M1"]},"R2":{"name":"B","name_en":"B","lat":38.0000,"lon":23.7300,"lines":["M1"]},"R3":{"name":"C","name_en":"C","lat":38.0200,"lon":23.7300,"lines":["M1","M2"]},"R4":{"name":"D","name_en":"D","lat":38.0200,"lon":23.7600,"lines":["M2"]},"R5":{"name":"E","name_en":"E","lat":38.0200,"lon":23.7900,"lines":["M2"]}},"departures":{},"headways":{"R1":3,"R2":3,"R3":3,"R4":3,"R5":3}}"##
        let rail = try Rail.load(Data(json.utf8))
        // a bus from far from A (2 km south) to A's station
        var stops: [String: StopIndex.Entry] = [:]
        let lats = [37.9620, 37.9660, 37.9700, 37.9740, 37.9780, 37.9799]
        for (i, lat) in lats.enumerated() {
            stops["b\(i)"] = try JSONDecoder().decode(StopIndex.Entry.self, from: Data(#"{"name":"b\#(i)","lat":\#(lat),"lon":23.7300,"lines":["100"]}"#.utf8))
        }
        let index = StopIndex(stops: stops, routes: [StopIndex.Route(line: "100", headsign: "A", stops: stops.keys.sorted())])
        let p = TripPlanner(index: index, rail: rail)
        let trips = p.plan(from: .init(name: "here", lat: 37.9620, lon: 23.7301), to: .init(name: "there", lat: 38.0201, lon: 23.7900))
        XCTAssertEqual(trips.first?.rides.map(\.line), ["100", "M1", "M2"])
    }

    /// Planned from the bus you're on: the first ride is that bus, with no walk and no wait.
    func testFromTheBusYoureOn() throws {
        let p = try planner()
        let trips = p.plan(from: .init(name: "bus", lat: 37.9720, lon: 23.7200), to: .init(name: "there", lat: 37.9880, lon: 23.7201),
                           onBus: .init(line: "100", ahead: ["2", "3", "4", "5", "6"]))
        XCTAssertEqual(trips.first?.legs.first?.mode, .bus)
        XCTAssertEqual(trips.first?.legs.first?.wait, 0)
        XCTAssertEqual(trips.first?.legs.first?.from.id, "2")
    }
}
