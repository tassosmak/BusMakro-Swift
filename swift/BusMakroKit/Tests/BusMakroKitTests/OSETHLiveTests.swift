import XCTest
@testable import BusMakroKit

/// OSETH's live data, asked for real (set OSETH_LIVE=1; skipped otherwise, it needs the network).
final class OSETHLiveTests: XCTestCase {
    func testStopAndLine() async throws {
        guard ProcessInfo.processInfo.environment["OSETH_LIVE"] != nil else { throw XCTSkip("set OSETH_LIVE=1") }
        let lines = try await OSETHLive.shared.stopLines(stopID: "1356")  // Plateia Aristotelous
        XCTAssertFalse(lines.isEmpty)
        print("1356:", lines.prefix(6).map { "\($0.line) \($0.arrivalsMinutes.prefix(2)) \($0.scheduled != nil ? "sched" : "")" })
        let live = try await OSETHLive.shared.live(line: "02K")
        print("02K buses:", live.vehicles.count, live.vehicles.prefix(3).map { "\($0.id)@\($0.variant ?? "-")" })
    }
}
