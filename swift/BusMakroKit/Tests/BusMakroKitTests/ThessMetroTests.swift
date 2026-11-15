import Foundation
import Testing
@testable import BusMakroKit

struct ThessMetroTests {
    /// 2026-11-16 is a Monday, 2026-11-20 a Friday.
    func at(_ day: Int, _ h: Int, _ m: Int) -> Date {
        var c = DateComponents(); c.year = 2026; c.month = 11; c.day = day; c.hour = h; c.minute = m
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        return cal.date(from: c)!
    }

    @Test func weekdayHours() {
        #expect(!ThessMetro.isOpen(at: at(16, 5, 0)))
        #expect(ThessMetro.isOpen(at: at(16, 5, 15)))
        #expect(ThessMetro.isOpen(at: at(16, 23, 59)))
        #expect(ThessMetro.isOpen(at: at(17, 0, 20)))   // Monday night, past midnight
        #expect(!ThessMetro.isOpen(at: at(17, 0, 45)))
    }

    @Test func fridayRunsLate() {
        #expect(ThessMetro.isOpen(at: at(21, 1, 30)))   // Friday night into Saturday
        #expect(!ThessMetro.isOpen(at: at(21, 2, 5)))
        #expect(ThessMetro.service(at: at(21, 1, 30)).last == at(21, 2, 0))
    }

    @Test func sundayNightClosesEarly() {
        #expect(ThessMetro.isOpen(at: at(23, 0, 15)))   // Sunday night (22nd) into Monday
        #expect(!ThessMetro.isOpen(at: at(23, 1, 0)))
    }
}
