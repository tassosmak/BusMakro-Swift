import Foundation

/// A to B with buses, trolleys, metro and tram: walk to a stop, ride, up to two changes (the second only when one is not enough), walk on.
///
/// Built on the routes every line takes (from the stop index) and STASY's stations. Ride times are
/// estimated from the distance between stops (buses) or stations (trains); waits are typical ones
/// here, and the app swaps the first wait for the real next arrival (OASA's live times, or the
/// train timetable) before showing the trips.
public struct TripPlanner: Sendable {
    /// Look for trips with two changes when one isn't enough (a feature flag in the app).
    nonisolated(unsafe) public static var twoChanges = true

    public enum Mode: String, Sendable, Hashable { case walk, bus, metro, tram }

    public struct Place: Sendable, Hashable {
        public let id: String       // a stop or station id ("" for a point that isn't one)
        public let name: String
        public let lat: Double
        public let lon: Double
        public init(id: String = "", name: String, lat: Double, lon: Double) {
            self.id = id; self.name = name; self.lat = lat; self.lon = lon
        }
    }

    public struct Leg: Sendable, Hashable {
        public let mode: Mode
        public let line: String        // "" for walking
        public let headsign: String
        public let from: Place
        public let to: Place
        public let stops: Int          // stops ridden (0 for walking)
        public let minutes: Int        // walking or riding
        public var wait: Int           // before boarding (0 for walking)
        public var waitIsLive = false  // a real arrival time, not a typical wait
        public let direction: String   // a train's direction ("0"/"1"), for its timetable
        /// The stops ridden through, boarding and alighting stops included (empty for walking).
        public var path: [Place] = []
        /// Other lines that make the same ride (same boarding and alighting stop) and their next live
        /// arrival in minutes: "take the first that comes" (Flow). The wait is the soonest of them all.
        public var also: [Also] = []
        public struct Also: Sendable, Hashable {
            public let line: String; public let minutes: Int
            public init(line: String, minutes: Int) { self.line = line; self.minutes = minutes }
        }
        /// Leaving now, the bus is due before you'd walk there: minutes until it's at the stop, when you'd
        /// make it running (Run or wait).
        public var run: Int?
        /// …and when you wouldn't: a stop further along where you can still catch it (Intercept).
        public var catchAt: Catch?
        public struct Catch: Sendable, Hashable {
            public let stop: Place; public let walk: Int; public let bus: Int
            public init(stop: Place, walk: Int, bus: Int) { self.stop = stop; self.walk = walk; self.bus = bus }
        }
    }

    public struct Trip: Sendable, Hashable, Identifiable {
        public var id: String { legs.map { $0.mode == .walk ? "w" : $0.line + "@" + $0.from.id }.joined(separator: ">") }
        public var legs: [Leg]
        public var minutes: Int { legs.reduce(0) { $0 + $1.minutes + $1.wait } }
        public var walking: Int { legs.filter { $0.mode == .walk }.reduce(0) { $0 + $1.minutes } }
        public var rides: [Leg] { legs.filter { $0.mode != .walk } }
        /// Late in the day: the last bus of the first ride and when to set off to catch it (Last ride home).
        public var last: Last?
        public struct Last: Sendable, Hashable {
            public let line: String; public let leaveBy: Date
            public init(line: String, leaveBy: Date) { self.line = line; self.leaveBy = leaveBy }
        }
    }

    /// One way of one line, with the minutes from its first stop to each stop.
    struct Pattern {
        let line: String, mode: Mode, headsign: String, direction: String
        let stops: [String]
        let cumulative: [Double]
    }

    /// Metres a minute along the streets: 75 (an average pace), or your own from Settings → Walking pace.
    public static var walkPerMinute: Double {
        let v = UserDefaults.standard.double(forKey: "walkPace")
        return v > 0 ? v : 75
    }
    /// Streets are longer than the straight line between two points: about 1.3× in Athens (the trip
    /// map's Apple walking directions came out twice the planner's straight-line minutes).
    static let streetFactor = 1.3
    static let busPerMinute = 270.0      // ~16 km/h along the road, between stops
    static let maxWalk = 750.0           // to the first stop / from the last one
    static let maxTransferWalk = 300.0
    static let changePenalty = 3.0       // a change feels longer than its minutes

    let patterns: [Pattern]
    let places: [String: Place]
    let at: [String: [(pattern: Int, index: Int)]]
    let grid: [Int: [String]]            // ~300 m cells → stops, for nearby lookups
    let stations: Set<String>            // the metro and tram stations (any city's ids)

    public init(index: StopIndex, rail: Rail?) {
        var places: [String: Place] = [:]
        for (id, e) in index.stops { places[id] = Place(id: id, name: e.name, lat: e.lat, lon: e.lon) }
        var patterns: [Pattern] = []
        for r in index.routes {
            let pts = r.stops.compactMap { places[$0] }
            guard pts.count == r.stops.count, pts.count > 1 else { continue }
            var cum = [0.0]
            for (a, b) in zip(pts, pts.dropFirst()) {
                cum.append(cum.last! + Geo.distance(a.lat, a.lon, b.lat, b.lon) * 1.2 / Self.busPerMinute + 0.25)  // + the stop itself
            }
            patterns.append(Pattern(line: r.line, mode: .bus, headsign: r.headsign, direction: "", stops: r.stops, cumulative: cum))
        }
        if let rail {
            for (id, s) in rail.stations { places[id] = Place(id: id, name: s.name, lat: s.lat, lon: s.lon) }
            for l in rail.lines {
                for d in l.dirs where d.stations.allSatisfy({ places[$0] != nil }) {  // a missing station crashed leg()
                    let per = l.kind == "tram" ? 2.5 : 2.0
                    patterns.append(Pattern(line: l.id, mode: l.kind == "tram" ? .tram : .metro, headsign: d.to, direction: d.d,
                                            stops: d.stations, cumulative: d.stations.indices.map { Double($0) * per }))
                }
            }
        }
        var at: [String: [(Int, Int)]] = [:]
        for (p, pat) in patterns.enumerated() { for (i, s) in pat.stops.enumerated() { at[s, default: []].append((p, i)) } }
        var grid: [Int: [String]] = [:]
        for (id, p) in places { grid[Self.cell(p.lat, p.lon), default: []].append(id) }
        self.patterns = patterns; self.places = places; self.at = at; self.grid = grid
        stations = Set(rail?.stations.keys.map { $0 } ?? [])
    }

    static func cell(_ lat: Double, _ lon: Double) -> Int { Int((lat * 370).rounded(.down)) * 100_000 + Int((lon * 290).rounded(.down)) }

    func near(_ lat: Double, _ lon: Double, within m: Double) -> [(id: String, metres: Double)] {
        let c = Self.cell(lat, lon), r = Int(ceil(m / 300))
        var out: [(String, Double)] = []
        for dy in -r...r { for dx in -r...r {
            for id in grid[c + dy * 100_000 + dx] ?? [] {
                guard let p = places[id] else { continue }
                let d = Geo.distance(lat, lon, p.lat, p.lon)
                if d <= m { out.append((id, d)) }
            }
        } }
        return out
    }

    static func walkMinutes(_ metres: Double) -> Double { metres * streetFactor / walkPerMinute }

    /// A typical wait before boarding (replaced by the real one for the first ride).
    static func typicalWait(_ mode: Mode) -> Double { mode == .metro ? 3 : mode == .tram ? 5 : 7 }

    /// The other bus lines that go from one stop to another, in that order (the same ride on another line).
    public func sameRide(from a: String, to b: String, except line: String) -> [String] {
        var out: Set<String> = []
        for (p, i) in at[a] ?? [] {
            let pat = patterns[p]
            guard pat.mode == .bus, pat.line != line, let j = pat.stops[(i + 1)...].firstIndex(of: b) else { continue }
            if j > i { out.insert(pat.line) }
        }
        return out.sorted()
    }

    /// A bus you'll miss at its stop, caught further along: the first stop ahead on its route that you can
    /// walk to before it gets there (a minute to spare, at most 15 minutes on foot, within 10 stops).
    /// `busMinutes`: when it reaches `stop`. Nil when there's none.
    public func intercept(line: String, at stop: String, busMinutes: Int, from me: Place, towards to: String? = nil) -> (stop: Place, walk: Int, bus: Int)? {
        for (p, i) in at[stop] ?? [] {
            let pat = patterns[p]
            guard pat.line == line, pat.mode == .bus else { continue }
            // the way it goes: towards where you get off, when known
            if let to, !pat.stops[i...].contains(to) { continue }
            for k in (i + 1)..<min(pat.stops.count, i + 11) {
                guard let s = places[pat.stops[k]] else { continue }
                let bus = Double(busMinutes) + pat.cumulative[k] - pat.cumulative[i]
                let walk = Self.walkMinutes(Geo.distance(me.lat, me.lon, s.lat, s.lon)).rounded(.up)
                if walk <= 15, walk + 1 <= bus { return (s, Int(walk), Int(bus.rounded())) }
            }
        }
        return nil
    }

    /// You're on a bus already: its line and the stops still ahead of it, the next one first.
    public struct OnBus: Sendable, Hashable {
        public let line: String
        public let ahead: [String]
        public init(line: String, ahead: [String]) { self.line = line; self.ahead = ahead }
    }

    /// The best few trips, fastest first, each with a different set of lines.
    /// `modes`: the kinds of ride allowed (nil: all); walking is always allowed.
    /// `onBus`: planned from the bus you're on: the first ride is that bus, to any stop ahead (no walk, no wait).
    public func plan(from a: Place, to b: Place, modes: Set<Mode>? = nil, limit: Int = 5, onBus: OnBus? = nil) -> [Trip] {
        // the lines at a stop, of the allowed kinds
        func on(_ stop: String) -> [(pattern: Int, index: Int)] {
            let all = at[stop] ?? []
            guard let modes else { return all }
            return all.filter { modes.contains(patterns[$0.pattern].mode) }
        }
        // stations a little further than stops: worth the walk for a train
        let origins = near(a.lat, a.lon, within: Self.maxWalk * 1.4).filter { stations.contains($0.id) || $0.metres <= Self.maxWalk }
        let dests = Dictionary(near(b.lat, b.lon, within: Self.maxWalk * 1.4)
            .filter { stations.contains($0.id) || $0.metres <= Self.maxWalk }.map { ($0.id, $0.metres) }, uniquingKeysWith: min)
        // every pattern's stops that are near B
        var destHits: [Int: [(index: Int, metres: Double)]] = [:]
        for (id, m) in dests { for (p, i) in on(id) { destHits[p, default: []].append((i, m)) } }

        struct Arrival { var minutes: Double; var pattern: Int; var board: Int; var alight: Int; var walk0: Double; var origin: String }
        var first: [String: Arrival] = [:]   // best arrival at every stop with one ride
        var found: [String: (Double, [Leg])] = [:]

        func leg(_ p: Int, _ i: Int, _ k: Int) -> Leg {
            let pat = patterns[p]
            return Leg(mode: pat.mode, line: pat.line, headsign: pat.headsign, from: places[pat.stops[i]]!, to: places[pat.stops[k]]!,
                       stops: k - i, minutes: Int((pat.cumulative[k] - pat.cumulative[i]).rounded()),
                       wait: Int(Self.typicalWait(pat.mode).rounded()), direction: pat.direction,
                       path: pat.stops[i...k].compactMap { places[$0] })
        }
        func walk(_ from: Place, _ to: Place, _ metres: Double) -> Leg {
            Leg(mode: .walk, line: "", headsign: "", from: from, to: to, stops: 0, minutes: max(1, Int(Self.walkMinutes(metres).rounded())),
                wait: 0, direction: "")
        }
        func keep(_ total: Double, _ legs: [Leg]) {
            let key = legs.filter { $0.mode != .walk }.map(\.line).joined(separator: ">")
            if found[key].map({ total < $0.0 }) ?? true { found[key] = (total, legs) }
        }

        // on a bus: its own route from the next stop on is the first ride
        if let bus = onBus, let first0 = bus.ahead.first,
           // the way of its line whose stops from here go on as the bus's do (the first few agree)
           let (p, i) = (at[first0] ?? []).first(where: { hit in
               let pat = patterns[hit.pattern], n = min(3, bus.ahead.count)
               return pat.line == bus.line && Array(pat.stops.dropFirst(hit.index).prefix(n)) == Array(bus.ahead.prefix(n))
           }) {
            let pat = patterns[p]
            for k in stride(from: i, to: pat.stops.count, by: 1) {
                let t = 1 + pat.cumulative[k] - pat.cumulative[i]  // about a minute to the next stop
                let s = pat.stops[k]
                if first[s].map({ t < $0.minutes }) ?? true {
                    first[s] = Arrival(minutes: t, pattern: p, board: i, alight: k, walk0: 0, origin: first0)
                }
                if let m = dests[s] {
                    keep(t + Self.walkMinutes(m), [walk(a, places[first0]!, 0), leg(p, i, k), walk(places[s]!, b, m)])
                }
            }
        }
        for (o, m0) in origins where onBus == nil {
            for (p, i) in on(o) {
                let pat = patterns[p]
                let start = Self.walkMinutes(m0) + Self.typicalWait(pat.mode)
                // a bus for a single stop is never worth its wait: walk instead
                for k in stride(from: i + (pat.mode == .bus ? 2 : 1), to: pat.stops.count, by: 1) {
                    let t = start + pat.cumulative[k] - pat.cumulative[i]
                    let s = pat.stops[k]
                    if first[s].map({ t < $0.minutes }) ?? true {
                        first[s] = Arrival(minutes: t, pattern: p, board: i, alight: k, walk0: m0, origin: o)
                    }
                    if let m = dests[s] {  // straight there
                        keep(t + Self.walkMinutes(m), [walk(a, places[o]!, m0), leg(p, i, k), walk(places[s]!, b, m)])
                    }
                }
            }
        }
        // one change: from any stop reached, walk a little to another line that goes near B
        for (s, arr) in first {
            guard let sp = places[s] else { continue }
            for (s2, m) in near(sp.lat, sp.lon, within: Self.maxTransferWalk) {
                for (q, j) in on(s2) where patterns[q].line != patterns[arr.pattern].line {
                    guard let hits = destHits[q] else { continue }
                    let pat = patterns[q]
                    for (k, md) in hits where k > j + (pat.mode == .bus ? 1 : 0) {
                        let t = arr.minutes + Self.walkMinutes(m) + Self.changePenalty + Self.typicalWait(pat.mode)
                            + pat.cumulative[k] - pat.cumulative[j] + Self.walkMinutes(md)
                        var legs = [walk(a, places[arr.origin]!, arr.walk0), leg(arr.pattern, arr.board, arr.alight)]
                        if s2 != s { legs.append(walk(sp, places[s2]!, m)) }
                        legs += [leg(q, j, k), walk(places[pat.stops[k]]!, b, md)]
                        keep(t, legs)
                    }
                }
            }
        }
        // two changes, only when one wasn't enough (slower to work out, and slower to ride)
        // (always looked for: in Athens bus → metro → another metro line is two changes, and it was never
        // tried while any slower one-change trip existed)
        if Self.twoChanges {
            struct Board { var minutes: Double; var from: String; var walk: Double }
            var boards: [Int: [Int: Board]] = [:]   // pattern → stop index → best time to board there
            for (s, arr) in first {
                guard let sp = places[s] else { continue }
                for (s2, m) in near(sp.lat, sp.lon, within: Self.maxTransferWalk) {
                    for (q, j) in on(s2) where patterns[q].line != patterns[arr.pattern].line {
                        let t = arr.minutes + Self.walkMinutes(m) + Self.changePenalty + Self.typicalWait(patterns[q].mode)
                        if boards[q]?[j].map({ t < $0.minutes }) ?? true { boards[q, default: [:]][j] = Board(minutes: t, from: s, walk: m) }
                    }
                }
            }
            struct Second { var minutes: Double; var pattern: Int; var board: Int; var alight: Int; var b: Board }
            var second: [String: Second] = [:]
            for (q, bs) in boards {
                let pat = patterns[q], gap = pat.mode == .bus ? 2 : 1
                var best: (base: Double, j: Int)? = nil
                for k in pat.stops.indices {
                    let jj = k - gap
                    if jj >= 0, let b = bs[jj], best.map({ b.minutes - pat.cumulative[jj] < $0.base }) ?? true {
                        best = (b.minutes - pat.cumulative[jj], jj)
                    }
                    guard let bb = best else { continue }
                    let t = bb.base + pat.cumulative[k], s = pat.stops[k]
                    if t < (first[s]?.minutes ?? .infinity), second[s].map({ t < $0.minutes }) ?? true {
                        second[s] = Second(minutes: t, pattern: q, board: bb.j, alight: k, b: bs[bb.j]!)
                    }
                }
            }
            for (s, sec) in second {
                guard let sp = places[s], let arr = first[sec.b.from], let fp = places[sec.b.from] else { continue }
                for (s3, m) in near(sp.lat, sp.lon, within: Self.maxTransferWalk) {
                    for (r, j) in on(s3) where patterns[r].line != patterns[sec.pattern].line {
                        guard let hits = destHits[r] else { continue }
                        let pat = patterns[r]
                        for (k, md) in hits where k > j + (pat.mode == .bus ? 1 : 0) {
                            let t = sec.minutes + Self.walkMinutes(m) + Self.changePenalty + Self.typicalWait(pat.mode)
                                + pat.cumulative[k] - pat.cumulative[j] + Self.walkMinutes(md)
                            let mid = patterns[sec.pattern].stops[sec.board]
                            var legs = [walk(a, places[arr.origin]!, arr.walk0), leg(arr.pattern, arr.board, arr.alight)]
                            if mid != sec.b.from { legs.append(walk(fp, places[mid]!, sec.b.walk)) }
                            legs.append(leg(sec.pattern, sec.board, sec.alight))
                            if s3 != s { legs.append(walk(sp, places[s3]!, m)) }
                            legs += [leg(r, j, k), walk(places[pat.stops[k]]!, b, md)]
                            keep(t, legs)
                        }
                    }
                }
            }
        }
        var trips = found.values.sorted { $0.0 < $1.0 }.map { Trip(legs: $0.1.filter { $0.mode != .walk || $0.minutes > 0 }) }
        if onBus != nil {
            // on the bus already: no walk to it, no wait for it
            trips = trips.map { t in
                var legs = t.legs
                if legs.first?.mode == .walk { legs.removeFirst() }
                if !legs.isEmpty, legs[0].line == onBus!.line { legs[0].wait = 0; legs[0].waitIsLive = true }
                return Trip(legs: legs)
            }
        }
        // walking can be the best way (not off a moving bus)
        let direct = Geo.distance(a.lat, a.lon, b.lat, b.lon)
        if direct < 2500, onBus == nil {
            let w = Trip(legs: [walk(a, b, direct)])
            // a ride that's no quicker than walking there, or has you walk more than the walk itself,
            // isn't worth offering ("walk 6 min, the 230 for 2 stops, walk 5 min" to a place 1 min away)
            trips.removeAll { $0.minutes >= w.minutes || $0.walking >= w.minutes }
            trips.insert(w, at: trips.firstIndex { $0.minutes > w.minutes } ?? trips.count)
        }
        // not ten variations of the same ride: one trip per first line, and none far slower than the best
        let best = trips.first?.minutes ?? 0
        var seen = Set<String>(), out: [Trip] = []
        for t in trips where t.minutes <= best + 40 && seen.insert(t.rides.prefix(2).map(\.line).joined(separator: ">").isEmpty ? "walk" : t.rides.prefix(2).map(\.line).joined(separator: ">")).inserted {
            out.append(t)
            if out.count == limit { break }
        }
        return out.sorted { $0.minutes < $1.minutes }
    }
}
