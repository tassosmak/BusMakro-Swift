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
    private let byStop: [String: [String]]   // stop -> pattern keys
    public let valid: [String]?

    public init(_ data: Data) throws {
        let f = try JSONDecoder().decode(File.self, from: data)
        patterns = f.p
        valid = f.valid
        var by: [String: [String]] = [:]
        for k in f.p.keys { by[k.split(separator: "|").prefix(2).joined(separator: "|"), default: []].append(k) }
        byStart = by
        var st: [String: [String]] = [:]
        for (k, p) in f.p { for stop in p.s.keys { st[stop, default: []].append(k) } }
        byStop = st
    }

    /// The trip's length in minutes for one leaving at `departing` (the hour's, that kind of day's).
    private static func minutes(_ p: Pattern, _ departing: Date) -> Double? {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let wd = cal.component(.weekday, from: departing)  // 1 Sunday … 7 Saturday
        let kind = wd == 1 ? "su" : wd == 7 ? "sa" : "wd"
        guard let hours = p.d[kind] ?? p.d["wd"] ?? p.d.values.first, hours.count == 24 else { return nil }
        return Double(hours[cal.component(.hour, from: departing)])
    }

    /// OASA's planned pace (m/s) from stop `a` to stop `b`, `metres` apart, around `at`: from any route
    /// pattern passing both in that order (lines sharing a road share its pace). nil when none does.
    public func pace(from a: String, to b: String, metres: Double, at: Date) -> Double? {
        guard metres > 50 else { return nil }
        for k in byStop[a] ?? [] {
            guard let p = patterns[k], let sa = p.s[a], let sb = p.s[b], sb > sa, let m = Self.minutes(p, at) else { continue }
            let secs = Double(sb - sa) / 1000 * m * 60
            guard secs > 0 else { continue }
            return min(20, max(1, metres / secs))
        }
        return nil
    }

    /// A trip's plan: each stop's share of it (thousandths) and its length leaving at a time.
    public func plan(line: String, first: String, last: String) -> (shares: [String: Int], minutes: @Sendable (Date) -> Double?)? {
        guard let p = patterns["\(line)|\(first)|\(last)"] else { return nil }
        return (p.s, { Self.minutes(p, $0) })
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
        guard let p, let share = p.s[stop], let minutes = Self.minutes(p, departing) else { return nil }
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

/// A trip that should be on the road by OASA's timetable and plan, with no live bus to show it:
/// where it would be now, between the stops its plan puts it between. Drawn faded, never as a bus.
public struct ScheduledBus: Identifiable, Sendable, Hashable {
    public let id: String
    public let departed: Date
    public let minutes: Double
    /// The route's stops in order: (stop, latitude, longitude, share of the trip in thousandths).
    let stops: [Stop]
    struct Stop: Sendable, Hashable { let id: String; let lat: Double; let lon: Double; let share: Int }

    /// Where it would be at `now` (nil before it leaves or once it's done).
    public func position(at now: Date) -> (Double, Double)? {
        let f = now.timeIntervalSince(departed) / (minutes * 60) * 1000
        guard f >= 0, f < 1000, stops.count >= 2 else { return nil }
        guard let i = stops.indices.dropFirst().first(where: { Double(stops[$0].share) > f }) else { return nil }
        let a = stops[i - 1], b = stops[i]
        let t = b.share > a.share ? (f - Double(a.share)) / Double(b.share - a.share) : 0
        return (a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t)
    }
}

extension OASAClient {
    /// The trips of a line's variants (`codes`) that left in the last few hours and haven't arrived
    /// by OASA's plan: each with its stops and their shares. Every request is a saved one most days.
    public func scheduledBuses(codes: [String], now: Date = Date()) async -> [ScheduledBus] {
        guard let table = StopTimes.shared else { return [] }
        var out: [ScheduledBus] = []
        for code in codes {
            guard let sched = try? await dailySchedule(code: code, day: now),
                  let routes = try? await call("webGetRoutes", [code]) as? [[String: Any]] else { continue }
            for r in routes {
                guard let rc = Self.opt(r["RouteCode"]), let stops = try? await routeStops(routeCode: rc), stops.count >= 2,
                      let plan = table.plan(line: code, first: stops[0].0, last: stops[stops.count - 1].0) else { continue }
                let marked = stops.compactMap { s in plan.shares[s.0].map { ScheduledBus.Stop(id: s.0, lat: s.1, lon: s.2, share: $0) } }
                guard marked.count >= 2 else { continue }
                let deps = Self.opt(r["RouteType"]) == "2" ? sched.come : sched.go
                for dep in deps where dep <= now && dep > now.addingTimeInterval(-4 * 3600) {
                    guard let m = plan.minutes(dep), now.timeIntervalSince(dep) < m * 60 else { continue }
                    out.append(ScheduledBus(id: "plan-\(rc)-\(Int(dep.timeIntervalSince1970))", departed: dep, minutes: m, stops: marked))
                }
            }
        }
        return out
    }
}
