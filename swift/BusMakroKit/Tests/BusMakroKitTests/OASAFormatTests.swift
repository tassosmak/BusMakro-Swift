import XCTest
@testable import BusMakroKit

/// OASA's answers as text or as numbers: in November 2026 it switched codes from "1151" to 1151,
/// and the timetables (which read them as text only) went empty.
final class OASAFormatTests: XCTestCase {
    func parsed(_ json: String) -> [String: Any] {
        try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
    }

    func testCodesAsTextOrNumbers() {
        let old = parsed(#"{"LineCode":"1151","RouteCode":"2045","hidden":"0"}"#)
        let new = parsed(#"{"LineCode":1151,"RouteCode":2045,"hidden":0}"#)
        for r in [old, new] {
            XCTAssertEqual(OASAClient.opt(r["LineCode"]), "1151")
            XCTAssertEqual(OASAClient.opt(r["RouteCode"]), "2045")
            XCTAssertEqual(OASAClient.str(r["hidden"]), "0")
        }
    }

    func testMissingAndEmpty() {
        let r = parsed(#"{"a":null,"b":""}"#)
        XCTAssertNil(OASAClient.opt(r["a"]))
        XCTAssertNil(OASAClient.opt(r["b"]))
        XCTAssertNil(OASAClient.opt(r["missing"]))
        XCTAssertEqual(OASAClient.str(r["missing"]), "")
    }

    func testDecimalsStayDecimals() {
        XCTAssertEqual(OASAClient.opt(parsed(#"{"d":22204.98}"#)["d"]), "22204.98")
    }

    func testBusOnTheRouteItDrives() {
        // an OASA-only bus (no feed variant) is put on the route whose road it is on, going its way
        let ids = ["S0", "S1", "S2"]
        let d = LineDetail(id: "T", variants: ["go": .init(headsign: "N", shape: [], stops: ids),
                                               "back": .init(headsign: "S", shape: [], stops: ids.reversed())],
                           stops: Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, .init(name: $1, lat: 37.95 + 0.003 * Double($0), lon: 23.7)) }))
        let north = Vehicle(id: "B", latitude: 37.9515, longitude: 23.7, bearing: 0, positionAt: nil, variant: "2045")
        let south = Vehicle(id: "C", latitude: 37.9515, longitude: 23.7, bearing: 180, positionAt: nil, variant: "2046")
        XCTAssertEqual(LineMath.bestVariant(for: north, detail: d), "go")
        XCTAssertEqual(LineMath.bestVariant(for: south, detail: d), "back")
        let far = Vehicle(id: "D", latitude: 38.2, longitude: 23.9, bearing: 0, positionAt: nil, variant: nil)
        XCTAssertNil(LineMath.bestVariant(for: far, detail: d), "nowhere near the line")
    }
}

final class OASAOnlyMovementTests: XCTestCase {
    let shape: [[Double]] = (0...20).map { [37.95 + 0.001 * Double($0), 23.70] }  // ~2.2 km due north

    func testFreshBusGlidesAlongItsRoad() {
        let v = Vehicle(id: "B", latitude: 37.955, longitude: 23.70, bearing: 0, positionAt: Date().addingTimeInterval(-20), variant: "go")
            .onRoad(shape, start: (37.95, 23.70))
        let r = Movement.route(for: v)
        XCTAssertNotNil(r, "has a road ahead")
        let now = Movement.position(v, route: r, hold: 0)
        XCTAssertGreaterThan(Geo.distance(37.955, 23.70, now.0, now.1), 30, "driven on from a 20 s old fix")
        XCTAssertGreaterThan(now.0, 37.955, "forwards, the way the route goes")
    }

    func testWaitingAtTheStartOrOldFixStaysPut() {
        for v in [Vehicle(id: "T", latitude: 37.9501, longitude: 23.70, bearing: 0, positionAt: Date(), variant: "go"),
                  Vehicle(id: "O", latitude: 37.955, longitude: 23.70, bearing: 0, positionAt: Date().addingTimeInterval(-300), variant: "go")] {
            let w = v.onRoad(shape, start: (37.95, 23.70))
            let p = Movement.position(w, route: Movement.route(for: w), hold: 0)
            XCTAssertLessThan(Geo.distance(v.latitude, v.longitude, p.0, p.1), 1, "\(v.id) doesn't drift")
        }
    }
}

final class OvershootTests: XCTestCase {
    /// A bus driven on from an old fix slows its guess (stops, lights): never minutes at full pace.
    func testOldFixDoesNotRunFarAhead() {
        let shape: [[Double]] = (0...60).map { [37.95 + 0.001 * Double($0), 23.70] }  // ~6.7 km
        let fix = Date()
        let v = Vehicle(id: "B", latitude: 37.95, longitude: 23.70, bearing: 0, positionAt: fix, variant: "go")
            .onRoad(shape, start: nil)
        let r = Movement.route(for: v)
        let at = { (s: Double) in Movement.position(v, route: r, hold: 0, now: fix.addingTimeInterval(s)) }
        let d20 = Geo.distance(37.95, 23.70, at(20).0, at(20).1), d240 = Geo.distance(37.95, 23.70, at(240).0, at(240).1)
        XCTAssertGreaterThan(d20, 40, "still glides right after a fix")
        XCTAssertLessThan(d240, 400, "four minutes on, not a kilometre ahead")
        XCTAssertGreaterThan(at(240).0, at(120).0, "still forwards, never back")
    }

    /// A new fix a little behind the marker: it waits there, and the bus catches up within a fix or two.
    func testHeldMarkerIsCaughtUp() {
        let shape: [[Double]] = (0...30).map { [37.95 + 0.001 * Double($0), 23.70] }
        let fix = Date()
        let v = Vehicle(id: "B", latitude: 37.95, longitude: 23.70, bearing: 0, positionAt: fix, variant: "go").onRoad(shape, start: nil)
        let r = Movement.route(for: v)!
        let held = Movement.position(v, route: r, hold: 120, now: fix.addingTimeInterval(1))
        XCTAssertGreaterThanOrEqual(Movement.along(r, held).d, 119, "no slide back")
        let later = Movement.position(v, route: r, hold: 120, now: fix.addingTimeInterval(120))
        let free = Movement.position(v, route: r, hold: 0, now: fix.addingTimeInterval(120))
        XCTAssertEqual(Movement.along(r, later).d, Movement.along(r, free).d, accuracy: 1, "the reckoned bus has caught up")
    }
}

final class OnceTests: XCTestCase {
    /// OASA lists a bus under each route it could be on: it shows once, at its freshest fix.
    func testEachBusOnce() {
        let old = Date(timeIntervalSince1970: 1000), new = Date(timeIntervalSince1970: 2000)
        let list = [
            Vehicle(id: "44578", latitude: 1, longitude: 1, bearing: nil, positionAt: old, variant: "a"),
            Vehicle(id: "44553", latitude: 2, longitude: 2, bearing: nil, positionAt: old, variant: "a"),
            Vehicle(id: "44578", latitude: 3, longitude: 3, bearing: nil, positionAt: new, variant: "b"),
        ]
        let once = OASAClient.once(list)
        XCTAssertEqual(once.map(\.id), ["44553", "44578"])
        XCTAssertEqual(once.first { $0.id == "44578" }?.latitude, 3)
    }
}

final class OfflineTests: XCTestCase {
    /// OASA's answers that don't change by the minute are kept, and found again by the same request.
    func testKeptAnswerComesBack() {
        let url = URL(string: "https://telematics.oasa.gr/api/?act=webGetStops&p1=TEST\(UUID().uuidString)")!
        XCTAssertNil(OASAClient.Offline.load(for: url))
        OASAClient.Offline.save(Data("[{\"StopCode\":\"1\"}]".utf8), for: url)
        XCTAssertEqual(OASAClient.Offline.load(for: url), Data("[{\"StopCode\":\"1\"}]".utf8))
        try? FileManager.default.removeItem(at: OASAClient.Offline.file(url))
        XCTAssertFalse(OASAClient.Offline.kept.contains("getStopArrivals"), "live arrivals are never kept")
    }

    /// A timetable fetched at 1 am on a Sunday is still OASA's Saturday: it's filed as Saturday's, and
    /// Sunday's day starts at 04:00 (the 810 showed Saturday's 7:50 on a Sunday, not 7:40).
    func testTimetableDayStartsAtFour() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let at = { (h: Int) in cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: h, minute: 30))! }  // a Sunday
        let url = URL(string: "https://telematics.oasa.gr/api/?act=getDailySchedule&line_code=1650")!
        XCTAssertTrue(OASAClient.Offline.weekdayKey(url, now: at(1)).absoluteString.hasSuffix("&weekday=7"), "1 am Sunday: Saturday's")
        XCTAssertTrue(OASAClient.Offline.weekdayKey(url, now: at(10)).absoluteString.hasSuffix("&weekday=1"), "10 am Sunday: Sunday's")
        XCTAssertEqual(cal.component(.day, from: OASAClient.Offline.dayStart(at(1))), 28)
        XCTAssertEqual(OASAClient.Offline.dayStart(at(10)), cal.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 4)))
    }

    /// Alerts survive a trip to disk (what shows with no signal).
    func testAlertsRoundTrip() throws {
        let a = ServiceAlert(title: "Line 040 detour", link: "https://www.oasa.gr/x", date: Date(timeIntervalSince1970: 1000), lines: ["040"], strike: false)
        let back = try JSONDecoder().decode([ServiceAlert].self, from: JSONEncoder().encode([a]))
        XCTAssertEqual(back, [a])
    }
}

final class CircularTests: XCTestCase {
    /// A loop out to a far point and back: it turns at the far point; a line between two ends has no turn.
    func testTurnOfALoop() {
        var stops: [String: LineDetail.StopInfo] = [:]
        let out = (0...5).map { i -> String in let id = "s\(i)"; stops[id] = .init(name: id, lat: 37.95 + 0.002 * Double(i), lon: 23.70); return id }
        let back = (1...4).reversed().map { i -> String in let id = "b\(i)"; stops[id] = .init(name: id, lat: 37.95 + 0.002 * Double(i), lon: 23.701); return id }
        let loop = LineDetail.Variant(headsign: "A - B (circular)", shape: [], stops: out + back + ["s0"])
        let line = LineDetail.Variant(headsign: "A - B", shape: [], stops: out)
        let d = LineDetail(id: "824", variants: ["l": loop, "o": line], stops: stops)
        XCTAssertEqual(d.turn(of: loop), 5, "turns at the far end")
        XCTAssertNil(d.turn(of: line), "a line between two ends doesn't turn")
        XCTAssertGreaterThan(d.minutes(of: loop, to: 5), 0)
    }
}

final class RouteChangeTests: XCTestCase {
    private func line(_ variants: [String: [String]]) -> LineDetail {
        var info: [String: LineDetail.StopInfo] = [:]
        for (i, s) in Set(variants.values.flatMap { $0 }).sorted().enumerated() { info[s] = .init(name: "Stop \(s)", lat: 37.9 + Double(i) * 0.001, lon: 23.7) }
        return LineDetail(id: "730", variants: variants.mapValues { .init(headsign: "End", shape: [], stops: $0) }, stops: info)
    }

    /// A route OASA marks as temporary: the usual stops it skips, in order, and the ones only it serves.
    func testTemporaryRoute() {
        let usual = line(["a": ["1", "2", "3", "4", "5", "6"]])
        let now = line(["t": ["1", "2", "9", "6"]])
        let c = RouteChange.between(usual: usual, now: now, temporary: ["t"])
        XCTAssertEqual(c?.notServed.map(\.id), ["3", "4", "5"])
        XCTAssertEqual(c?.temporary, ["9"])
        XCTAssertEqual(c?.temporaryRoutes, ["t"])
    }

    /// 810's first bus on to Piraeus: an extra route, but a regular one (not marked temporary).
    func testRegularExtraRouteIsNoChange() {
        let usual = line(["a": ["1", "2", "3", "4"]])
        let now = line(["a": ["1", "2", "3", "4"], "b": ["1", "2", "7", "8", "9"]])
        XCTAssertNil(RouteChange.between(usual: usual, now: now, temporary: []))
    }

    /// OASA's names: "[ΠΡΟΣΩΡΙΝΗ ΛΟΓΩ ΕΡΓΩΝ]" and "Προσωρινή…" are temporary; "[ΕΩΣ …]" is not.
    func testTemporaryNames() {
        XCTAssertTrue(RouteChange.isTemporary("ΑΧΑΡΝΑΙ - ΚΗΦΙΣΙΑ [ΠΡΟΣΩΡΙΝΗ ΛΟΓΩ ΕΡΓΩΝ]"))
        XCTAssertTrue(RouteChange.isTemporary("ΑXAΡΝΑΙ - Κ. ΜΥΛΟΣ - ΣΤ. ΚΑΤΩ ΠΑΤΗΣΙΑ [Προσωρινή λόγω έργων]"))
        XCTAssertFalse(RouteChange.isTemporary("ΣΧΙΣΤΟ - ΣΤ.ΚΟΡΥΔΑΛΛΟΣ [ΕΩΣ ΓΟΥΝΑΡΗ-ΠΕΙΡΑΙΑΣ]"))
        XCTAssertFalse(RouteChange.isTemporary("ΠΕΡΙΣΣΟΣ - ΛΑΜΠΡΙΝΗ - ΟΜΟΝΟΙΑ [ΕΝΑΛΛΑΚΤΙΚΗ ΛΟΓΩ ΛΑΪΚΗΣ ΚΑΘΕ ΣΑΒΒΑΤΟ ΕΩΣ 18:00]"))
    }
}
