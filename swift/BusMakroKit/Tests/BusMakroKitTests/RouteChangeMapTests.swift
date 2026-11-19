import XCTest
@testable import BusMakroKit

/// A detour keeps what the map needs: the usual route's shape and where its skipped stops are.
final class RouteChangeMapTests: XCTestCase {
    func testDetourKeepsUsualShapeAndSkippedStops() throws {
        let s: [String: LineDetail.StopInfo] = [
            "a": .init(name: "A", lat: 1, lon: 1), "b": .init(name: "B", lat: 2, lon: 2),
            "c": .init(name: "C", lat: 3, lon: 3), "d": .init(name: "D", lat: 4, lon: 4), "x": .init(name: "X", lat: 9, lon: 9),
        ]
        let usual = LineDetail(id: "1", variants: ["u": .init(headsign: "", shape: [[1, 1], [4, 4]], stops: ["a", "b", "c", "d"])], stops: s)
        let now = LineDetail(id: "1", variants: ["t": .init(headsign: "", shape: [[1, 1], [9, 9], [4, 4]], stops: ["a", "x", "d"])], stops: s)
        let c = try XCTUnwrap(RouteChange.between(usual: usual, now: now, temporary: ["t"]))
        XCTAssertEqual(c.notServed.map(\.id), ["b", "c"])
        XCTAssertEqual(c.notServedAt["b"], [2, 2])
        XCTAssertEqual(c.usualShapes, [[[1, 1], [4, 4]]])
        XCTAssertEqual(c.temporary, ["x"])
    }
}
