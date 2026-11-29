import Foundation

/// OASA's own planned time at every stop (its GTFS, made small by tools/stop_times.py): for each route
/// pattern, each stop's share of the trip and the trip's length by hour and kind of day. Without it a
/// scheduled bus's time at a stop was guessed from the distance at 3.2 m/s; OASA's plan for the 810's
/// loop is 35 min late at night and 50 at midday, and the guess said about an hour.
public final class StopTimes: @unchecked Sendable {
    private struct Pattern: Decodable { let s: [String: Int]; let d: [String: [Int]] }
    private struct File: Decodable { let valid: [String]?; let p: [String: Pattern] }

    private let patterns: [String: Pattern]
    private let byStart: [String: [String]]  // "line|first stop" -> pattern keys
    public let valid: [String]?

    public init(_ data: Data) throws {
        let f = try JSONDecoder().decode(File.self, from: data)
        patterns = f.p
        valid = f.valid
        var by: [String: [String]] = [:]
        for k in f.p.keys { by[k.split(separator: "|").prefix(2).joined(separator: "|"), default: []].append(k) }
        byStart = by
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var loaded: StopTimes?
    /// The table in use (nil: none, so times are guessed from the distance).
    public static var shared: StopTimes? {
        get { lock.lock(); defer { lock.unlock() }; return loaded }
        set { lock.lock(); loaded = newValue; lock.unlock() }
    }

    /// Seconds from the first stop to `stop` on a trip of `line` leaving the first stop at `departing`:
    /// the pattern with the same first and last stop, else the line's other one from that first stop.
    public func seconds(line: String, first: String, last: String, stop: String, departing: Date) -> TimeInterval? {
        let p = patterns["\(line)|\(first)|\(last)"]
            ?? byStart["\(line)|\(first)"]?.lazy.compactMap { self.patterns[$0] }.first { $0.s[stop] != nil }
        guard let p, let share = p.s[stop] else { return nil }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let wd = cal.component(.weekday, from: departing)  // 1 Sunday … 7 Saturday
        let kind = wd == 1 ? "su" : wd == 7 ? "sa" : "wd"
        guard let hours = p.d[kind] ?? p.d["wd"] ?? p.d.values.first, hours.count == 24 else { return nil }
        let minutes = Double(hours[cal.component(.hour, from: departing)])
        return Double(share) / 1000 * minutes * 60
    }
}

extension OASAClient {
    /// How long a bus leaving the route's first stop at `departing` takes to reach stop `i`:
    /// OASA's plan when there is one, else the distance stop to stop at the usual pace.
    static func travel(line: String, stops: [(String, Double, Double)], to i: Int, departing: Date) -> TimeInterval {
        if let s = StopTimes.shared?.seconds(line: line, first: stops[0].0, last: stops[stops.count - 1].0, stop: stops[i].0, departing: departing) {
            return s
        }
        var metres = 0.0
        for k in 0..<i { metres += Geo.distance(stops[k].1, stops[k].2, stops[k + 1].1, stops[k + 1].2) }
        return metres / pace
    }
}
