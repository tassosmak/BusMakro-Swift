import Foundation

/// Where to draw a bus between GPS fixes, with the Mac app's rules (map.html):
/// drive only along `path` (the road to its next stop) at `path_speeds`, from `position_at`, for at
/// most 90 s, and only when it's moving; a new fix that lands up to 150 m behind the drawn marker
/// holds the marker there instead of sliding it back.
public enum Movement {
    public static let maxDeadReckoning: TimeInterval = 240  // the feed's fixes are often 60-120 s old; 90 s froze them
    public static let holdMetres = 150.0
    /// Feed gliding (a Debug flag): buses drive on athens-transit-rt's own fixes, road and pace, and a
    /// new fix eases the marker over to it instead of holding or jumping. Set once at launch.
    nonisolated(unsafe) public static var feedGliding = false
    /// Seconds for a correction to fade (about two thirds of the gap closed in this time).
    static let easeSeconds = 5.0

    /// A route as (latitude, longitude) points with cumulative metres.
    public struct Route: Sendable {
        public let pts: [(Double, Double)]
        public let cum: [Double]
        let speeds: [Double?]
        let speed: Double?
        /// OASA's planned pace here (its GTFS), for the steps the feed gives no speed for.
        var planned: Double? = nil
        public var total: Double { cum.last ?? 0 }
    }

    /// A route through these [latitude, longitude] points (nil with fewer than two).
    static func make(_ points: [[Double]], speed: Double? = nil) -> Route? {
        guard points.count >= 2 else { return nil }
        let pts = points.map { ($0[0], $0[1]) }
        var cum = [0.0]
        for i in 1..<pts.count { cum.append(cum[i - 1] + Geo.distance(pts[i - 1].0, pts[i - 1].1, pts[i].0, pts[i].1)) }
        return Route(pts: pts, cum: cum, speeds: [], speed: speed)
    }

    public static func route(for v: Vehicle, planned: Double? = nil) -> Route? {
        // the road to the next stop, then on past it: GPS fixes arrive 30-50 s old, so a bus driven
        // only to its next stop had usually already reached it and sat still until the next fix
        let joined = (v.path ?? []) + (v.pathBeyond ?? []).dropFirst((v.path?.isEmpty ?? true) ? 0 : 1)
        guard joined.count >= 2 else { return nil }
        let pts = joined.map { ($0[0], $0[1]) }
        var cum = [0.0]
        for i in 1..<pts.count { cum.append(cum[i - 1] + Geo.distance(pts[i - 1].0, pts[i - 1].1, pts[i].0, pts[i].1)) }
        let moving = (v.speed ?? 0) > 0 && !(feedGliding && v.atTerminus == true)
        return Route(pts: pts, cum: cum, speeds: v.pathSpeeds ?? [], speed: moving ? v.speed : nil, planned: planned)
    }

    /// Seconds of driving to assume `age` seconds after a fix: all of the first ones, then fewer and
    /// fewer (stops and lights), never more than `taper`. Driven at full pace for minutes, a bus ran far
    /// ahead of where it was, and the next fix pulled it back.
    static let taper = 75.0
    static func driving(_ age: Double) -> Double { taper * (1 - exp(-age / taper)) }

    /// Metres along the route after `secs`, at the step speeds (a missing step at OASA's planned pace,
    /// else `speed`, else 1.5 m/s).
    static func travelled(_ r: Route, _ secs: Double) -> Double {
        var d = 0.0, t = secs, i = 0
        while d < r.total {
            let seg = min(200, r.total - d)
            let v = (i < r.speeds.count ? r.speeds[i] : nil) ?? r.planned ?? r.speed ?? 1.5
            let dt = seg / v
            if t <= dt { return d + t * v }
            d += seg; t -= dt; i += 1
        }
        return r.total
    }

    public static func point(_ r: Route, at d: Double) -> (Double, Double) {
        var i = 1
        while i < r.pts.count - 1 && r.cum[i] < d { i += 1 }
        let a = r.pts[i - 1], b = r.pts[i], seg = r.cum[i] - r.cum[i - 1]
        let f = seg > 0 ? min(1, max(0, (d - r.cum[i - 1]) / seg)) : 1
        return (a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f)
    }

    /// Where `p` lies along the route: (metres from it, metres along it).
    public static func along(_ r: Route, _ p: (Double, Double)) -> (off: Double, d: Double) {
        var best = (off: Double.infinity, d: 0.0)
        for i in 1..<r.pts.count {
            let a = r.pts[i - 1], b = r.pts[i], k = cos(a.0 * .pi / 180)
            let bx = (b.1 - a.1) * k, by = b.0 - a.0, px = (p.1 - a.1) * k, py = p.0 - a.0
            let L = bx * bx + by * by
            let f = L > 0 ? max(0, min(1, (px * bx + py * by) / L)) : 0
            let off = hypot(px - bx * f, py - by * f) * 111_320
            if off < best.off { best = (off, r.cum[i - 1] + (r.cum[i] - r.cum[i - 1]) * f) }
        }
        return best
    }

    /// The bus's position now: its fix, or driven along its road (never behind `hold` metres).
    public static func position(_ v: Vehicle, route: Route?, hold: Double, now: Date = Date()) -> (Double, Double) {
        guard let r = route else { return (v.latitude, v.longitude) }
        let age = v.positionAt.map { now.timeIntervalSince($0) } ?? 0
        let secs = r.speed != nil ? driving(min(max(0, age), maxDeadReckoning)) : 0
        let ahead = travelled(r, secs)
        // held ahead of the fix: creep on from there (not frozen: a bus that had stopped at a stop sat
        // still long after it drove off), slowly enough that the reckoned bus catches up and passes it
        // before the next fix, rather than the marker staying ahead and jumping back
        return point(r, at: hold > 0 ? max(ahead, hold + ahead * 0.25) : ahead)
    }

    /// Feed gliding: where the bus is now, driven on from its fix, plus what is left of the gap between
    /// the marker and the new fix (`offset` metres along the road at `since`), fading out. A fix behind
    /// the marker slows it down for a few seconds and one ahead speeds it up, so it never jumps.
    public static func eased(_ v: Vehicle, route: Route?, offset: Double, since: Date, now: Date = Date()) -> (Double, Double) {
        guard let r = route else { return (v.latitude, v.longitude) }
        let age = v.positionAt.map { now.timeIntervalSince($0) } ?? 0
        let ahead = travelled(r, r.speed != nil ? driving(min(max(0, age), maxDeadReckoning)) : 0)
        let left = offset * exp(-max(0, now.timeIntervalSince(since)) / easeSeconds)
        return point(r, at: max(0, ahead + left))
    }

    /// Feed gliding: metres from the new fix's reckoned spot to the marker, along the new road (0 when
    /// the marker isn't on it or is too far off to ease: then it moves straight there).
    public static func offset(drawn: (Double, Double), for v: Vehicle, on r: Route?, now: Date = Date()) -> Double {
        guard let r else { return 0 }
        let a = along(r, drawn)
        let age = v.positionAt.map { now.timeIntervalSince($0) } ?? 0
        let ahead = travelled(r, r.speed != nil ? driving(min(max(0, age), maxDeadReckoning)) : 0)
        let gap = a.d - ahead
        return a.off < 40 && abs(gap) < 400 ? gap : 0
    }

    /// The stop a bus reaches next on a route (stop ids in order, with where each is), up to and
    /// including `target`: the first one ahead of it along the shape. nil when the bus isn't on it.
    public static func nextStop(_ shape: [[Double]], stops: [(id: String, lat: Double, lon: Double)], target: String,
                                bus: (Double, Double)) -> String? {
        guard let r = make(shape) else { return nil }
        let b = along(r, bus)
        guard b.off < 150, let end = stops.firstIndex(where: { $0.id == target }) else { return nil }
        return stops[...end].first { along(r, ($0.lat, $0.lon)).d > b.d + 15 }?.id
    }

    /// The stretch of a route's shape from a bus to a stop ([latitude, longitude] pairs), both ends
    /// on the road; nil when the bus isn't on this route or is past the stop.
    public static func slice(_ shape: [[Double]], from bus: (Double, Double), to stop: (Double, Double)) -> [[Double]]? {
        guard let r = make(shape) else { return nil }
        let a = along(r, bus), b = along(r, stop)
        guard a.off < 150, b.off < 80, a.d < b.d else { return nil }
        var out = [[point(r, at: a.d).0, point(r, at: a.d).1]]
        for (i, p) in r.pts.enumerated() where r.cum[i] > a.d && r.cum[i] < b.d { out.append([p.0, p.1]) }
        let e = point(r, at: b.d)
        out.append([e.0, e.1])
        return out
    }

    /// How far along the new route to hold a marker drawn at `drawn` (0 = don't hold).
    public static func hold(drawn: (Double, Double), on r: Route?) -> Double {
        guard let r else { return 0 }
        let a = along(r, drawn)
        return a.off < 40 && a.d > 0 && a.d <= holdMetres ? a.d : 0
    }
}
