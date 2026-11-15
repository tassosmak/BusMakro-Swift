import Foundation

/// Today's runs of a line as athens-transit-rt saw them (`/v1/lines/{id}/schedule`): each timetabled
/// departure, and whether a bus was ever seen running it.
public struct LineRuns: Sendable, Decodable {
    public struct Direction: Sendable, Decodable {
        public let headsign: String?
        public let departures: [Run]
    }
    public struct Run: Sendable, Decodable {
        public let t: String       // "HH:mm", Athens time
        public let seen: Bool?
    }
    public let line: String
    public let date: String?       // "yyyy-MM-dd"
    public let expired: Bool?
    public let directions: [Direction]

    /// A departure counts as not run once this long has passed with no bus on it (late starts happen).
    public static let grace: TimeInterval = 15 * 60
    /// …and only between runs that were seen within this long before and after it: a gap in the
    /// feed itself (the server down for an hour) leaves whole stretches unseen, and isn't a cancellation.
    public static let window: TimeInterval = 90 * 60

    /// The departures among `times` (one section of the timetable, today) that never ran. The section
    /// is matched to the direction sharing the most of its times (OASA's and the feed's directions
    /// don't share names or order).
    public func missed(_ times: [Date], now: Date = Date()) -> Set<Date> {
        guard expired != true, !times.isEmpty else { return [] }
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = OASAClient.athens
        let mine = Set(times.map { f.string(from: $0) })
        guard let dir = directions.max(by: { a, b in
            a.departures.filter { mine.contains($0.t) }.count < b.departures.filter { mine.contains($0.t) }.count
        }), dir.departures.contains(where: { mine.contains($0.t) }) else { return [] }
        let byTime = Dictionary(dir.departures.map { ($0.t, $0.seen) }, uniquingKeysWith: { a, b in (a ?? false) || (b ?? false) })
        let seen = times.filter { byTime[f.string(from: $0)] == true }
        return Set(times.filter { t in
            guard byTime[f.string(from: t)] == false, now.timeIntervalSince(t) > Self.grace else { return false }
            let before = seen.contains { $0 < t && t.timeIntervalSince($0) <= Self.window }
            let after = seen.contains { $0 > t && $0.timeIntervalSince(t) <= Self.window }
            return before && after
        })
    }
}

extension TransitClient {
    /// Today's runs of an Athens line, with which ones a bus was seen on.
    public func runs(line: String) async throws -> LineRuns {
        try await get(Self.live.appendingPathComponent("v1/lines").appendingPathComponent(line).appendingPathComponent("schedule"), as: LineRuns.self)
    }
}
