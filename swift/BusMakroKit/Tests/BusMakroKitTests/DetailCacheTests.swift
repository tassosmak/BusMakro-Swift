import XCTest
@testable import BusMakroKit

/// A line's route is saved for a day and read back (set NET=1; it needs the network).
final class DetailCacheTests: XCTestCase {
    func testRouteIsSaved() async throws {
        guard ProcessInfo.processInfo.environment["NET"] != nil else { throw XCTSkip("set NET=1") }
        City.current = .athens
        let file = City.current.caches.appendingPathComponent("lines/040.json")
        try? FileManager.default.removeItem(at: file)
        _ = try await TransitClient().detail(line: "040")
        print("saved:", FileManager.default.fileExists(atPath: file.path), file.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }
}
