import XCTest
@testable import BusMakroKit

/// OASA's per-stop plan: a stop's share of the trip times the trip's length that hour and day.
final class StopTimesTests: XCTestCase {
    let json = #"{"valid":["20261109","20261130"],"p":{"1650|999|999":{"s":{"999":0,"280100":35,"500":500},"d":{"wd":[50,50,50,50,50,40,40,45,50,50,50,50,50,50,50,50,50,50,45,45,40,40,40,35],"su":[35,35,35,35,35,35,35,35,40,40,40,40,40,40,40,40,40,40,40,40,40,40,35,35]}}}}"#

    func testShareOfTheTripAtThatHour() throws {
        let t = try StopTimes(Data(json.utf8))
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let sunday740 = cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 7, minute: 40))!
        let monday840 = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 8, minute: 40))!
        XCTAssertEqual(t.seconds(line: "1650", first: "999", last: "999", stop: "500", departing: sunday740), 0.5 * 35 * 60)
        XCTAssertEqual(t.seconds(line: "1650", first: "999", last: "999", stop: "500", departing: monday840), 0.5 * 50 * 60)
        XCTAssertEqual(t.seconds(line: "1650", first: "999", last: "999", stop: "999", departing: monday840), 0)
        // another last stop (a short run from the same start): the line's pattern that has the stop
        XCTAssertEqual(t.seconds(line: "1650", first: "999", last: "123", stop: "500", departing: monday840), 0.5 * 50 * 60)
        XCTAssertNil(t.seconds(line: "1650", first: "999", last: "999", stop: "777", departing: monday840))
        XCTAssertNil(t.seconds(line: "040", first: "999", last: "999", stop: "500", departing: monday840))
    }

    /// Without the table, the guess from the distance as before.
    func testFallsBackToPace() {
        StopTimes.shared = nil
        let stops = [("1", 37.9, 23.7), ("2", 37.9, 23.71)]
        let d = Geo.distance(37.9, 23.7, 37.9, 23.71)
        XCTAssertEqual(OASAClient.travel(line: "x", stops: stops, to: 1, departing: Date()), d / OASAClient.pace, accuracy: 0.001)
    }

    /// The planned pace over a stretch: its share of the trip, that hour's trip length.
    func testPace() throws {
        let t = try StopTimes(Data(json.utf8))
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let monday840 = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 8, minute: 40))!
        // 280100 → 500: 465 thousandths of a 50 min trip = 1395 s for 2790 m: 2 m/s
        XCTAssertEqual(t.pace(from: "280100", to: "500", metres: 2790, at: monday840)!, 2, accuracy: 0.01)
        XCTAssertNil(t.pace(from: "500", to: "280100", metres: 2790, at: monday840), "the wrong way along it")
    }

    /// A scheduled trip is drawn between the stops its plan puts it between, and only while it runs.
    func testScheduledPosition() {
        let left = Date(timeIntervalSince1970: 1_000_000)
        let b = ScheduledBus(id: "x", departed: left, minutes: 10, stops: [
            .init(id: "a", lat: 0, lon: 0, share: 0), .init(id: "b", lat: 1, lon: 0, share: 500), .init(id: "c", lat: 1, lon: 1, share: 1000)])
        XCTAssertNil(b.position(at: left.addingTimeInterval(-1)))
        XCTAssertEqual(b.position(at: left.addingTimeInterval(150))!.0, 0.5, accuracy: 1e-9)   // a quarter: halfway to b
        XCTAssertEqual(b.position(at: left.addingTimeInterval(450))!.1, 0.5, accuracy: 1e-9)   // three quarters: halfway b to c
        XCTAssertNil(b.position(at: left.addingTimeInterval(601)))
    }
}
