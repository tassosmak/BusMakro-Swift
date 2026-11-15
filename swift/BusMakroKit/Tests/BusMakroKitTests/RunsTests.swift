import Foundation
import Testing
@testable import BusMakroKit

/// Departures that never ran: only past ones, only between seen ones, matched to the right direction.
struct RunsTests {
    func date(_ hm: String) -> Date {
        var c = DateComponents(); c.year = 2026; c.month = 11; c.day = 15
        c.hour = Int(hm.prefix(2)); c.minute = Int(hm.suffix(2))
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        return cal.date(from: c)!
    }
    func runs(_ a: [(String, Bool)], _ b: [(String, Bool)] = [("06:00", true)]) throws -> LineRuns {
        func dir(_ r: [(String, Bool)]) -> [String: Any] { ["headsign": "X", "departures": r.map { ["t": $0.0, "seen": $0.1] }] }
        let json: [String: Any] = ["line": "040", "date": "2026-11-15", "expired": false, "directions": [dir(b), dir(a)]]
        return try JSONDecoder().decode(LineRuns.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func pastUnseenBetweenSeenIsMissed() throws {
        let r = try runs([("08:00", true), ("08:20", false), ("08:40", true), ("09:00", false), ("09:20", false)])
        let times = ["08:00", "08:20", "08:40", "09:00", "09:20"].map(date)
        // 09:00 is past its grace but nothing seen after it yet: maybe the feed, maybe late: not marked
        #expect(r.missed(times, now: date("09:30")) == [date("08:20")])
    }

    @Test func feedGapIsNotACancellation() throws {
        let r = try runs([("08:00", true), ("08:20", false), ("09:00", false), ("10:00", false), ("11:30", true)])
        #expect(r.missed(["08:00", "08:20", "09:00", "10:00", "11:30"].map(date), now: date("12:00")).isEmpty)
    }

    @Test func expiredScheduleMarksNothing() throws {
        let json = #"{"line":"040","expired":true,"directions":[{"headsign":"X","departures":[{"t":"08:00","seen":true},{"t":"08:20","seen":false},{"t":"08:40","seen":true}]}]}"#
        let r = try JSONDecoder().decode(LineRuns.self, from: Data(json.utf8))
        #expect(r.missed(["08:00", "08:20", "08:40"].map(date), now: date("10:00")).isEmpty)
    }
}
