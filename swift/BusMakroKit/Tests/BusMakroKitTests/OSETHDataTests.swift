import XCTest
@testable import BusMakroKit

/// OSETH's GTFS turned into the app's lines, routes and timetables. Runs on a real release when one is
/// at $OSETH_GTFS (a zip from data.gov.gr), else is skipped.
final class OSETHDataTests: XCTestCase {
    func testBuildsARelease() throws {
        guard let path = ProcessInfo.processInfo.environment["OSETH_GTFS"], let zip = FileManager.default.contents(atPath: path)
        else { throw XCTSkip("set OSETH_GTFS to a GTFS zip") }
        let t0 = Date()
        let b = try OSETHData.build(zip: zip, version: "test")
        print("built in \(Date().timeIntervalSince(t0)) s: \(b.index.lines.count) lines, \(b.index.services.count) services")
        XCTAssertGreaterThan(b.index.lines.count, 150)
        let k = try XCTUnwrap(b.files["02K"])
        XCTAssertGreaterThanOrEqual(k.detail.variants.count, 2)
        let v = try XCTUnwrap(k.detail.variants.values.first { $0.headsign.contains("ΙΚΕΑ-Κ.Τ.Ε.Λ") })
        XCTAssertEqual(v.stops.first, "15076")
        XCTAssertGreaterThan(v.shape.count, 100)
        XCTAssertNotNil(k.detail.stops["1024"])
        XCTAssertGreaterThan(k.departures.count, 50)
        print("02K:", k.detail.variants.map { "\($0.value.headsign) \($0.value.stops.count) stops" }, k.departures.count, "departures")
        XCTAssertNotNil(b.index.lines.first { $0.id == "01" }?.nameEnglish)
        // a Thursday in the release (staseis-rt, from an older release, says 05:00, 05:15, 05:30, 05:45, 06:00 towards KTEL)
        let thu = Set(k.departures.map(\.s).filter { b.index.services[$0]?.contains("20260730") ?? false })
        let firsts = k.departures.filter { $0.d == 0 && thu.contains($0.s) }.map(\.m).sorted().prefix(5)
        print("02K Thursday:", firsts.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) })
    }

    func testMinutes() {
        XCTAssertEqual(OSETHData.minutes("05:15:00"), 315)
        XCTAssertEqual(OSETHData.minutes("25:10:00"), 1510)
    }

    func testQuotedCSV() {
        XCTAssertEqual(CSV.fields(#"1,"a, b",c"#), ["1", "a, b", "c"])
    }
}
