import Foundation

/// OASA's telematics API (telematics.oasa.gr). It answers only POST; positional parameters go as
/// p1, p2, … and every number comes back as a string.
public struct OASAClient: Sendable {
    public static let base = URL(string: "https://telematics.oasa.gr/api/")!
    let session: URLSession

    public init(session: URLSession = OASAClient.shared) { self.session = session }

    /// Its own session: the shared one lets only a few requests per host run at once, so a stop's
    /// times queued behind timetable and favourite lookups (10-20 s while OASA answers in 0.5 s).
    public static let shared: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpMaximumConnectionsPerHost = 16
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        #if DEBUG
        BadNetwork.protocols(c)  // the Debug menu's bad-network simulator (not in App Store builds)
        #endif
        return URLSession(configuration: c)
    }()

    /// Answers kept for a short while, and one request shared by everyone asking at the same time.
    actor Recent {
        static let shared = Recent()
        private var kept: [String: (at: Date, task: Task<Any, Error>)] = [:]
        func forget() { kept = [:] }
        func get(_ key: String, for seconds: TimeInterval, _ fetch: @escaping @Sendable () async throws -> Any) async throws -> Any {
            if let k = kept[key], Date().timeIntervalSince(k.at) < seconds { return try await k.task.value }
            let task = Task { try await fetch() }
            kept[key] = (Date(), task)
            do { return try await task.value } catch { kept[key] = nil; throw error }
        }
    }

    /// Opens the connections to OASA and the live feed ahead of time (at launch, back in the app): on 3G
    /// each new secure connection costs a second or two, which used to land on your first tap.
    /// A refresh you asked for: nothing from the last seconds' (or the hour's) memory, all asked again.
    public static func forgetRecent() async { await Recent.shared.forget() }

    public static func warmUp() {
        for (url, session) in [(base, shared), (TransitClient.live, URLSession.shared)] {
            var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            r.httpMethod = "HEAD"
            session.dataTask(with: r).resume()  // the answer doesn't matter
        }
    }

    /// Answers that change by the minute: asked first on the network, given up on quickly (the saved
    /// times show instead), and tried once more straight away when a weak signal drops them.
    static let liveActs: Set<String> = ["getStopArrivals", "getBusLocation"]

    private func fetch(_ url: URL, live: Bool) async throws -> Data {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: live ? 5 : 15)  // live answers, never cached
        req.httpMethod = "POST"
        req.networkServiceType = live ? .responsiveData : .default  // ahead of timetables and routes on a slow link
        for attempt in 0..<(live ? 2 : 1) {
            do {
                return try await NetHealth.measure {
                    let (d, resp) = try await session.data(for: req)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                    return d
                }
            } catch let e as URLError where attempt == 0 && live && Self.offline(e) {
                try await Task.sleep(for: .seconds(1.5))  // a dropped request on a weak signal: once more, soon
            }
        }
        throw URLError(.timedOut)
    }

    func call(_ act: String, _ args: [String] = [], named: [String: String] = [:]) async throws -> Any {
        var comps = URLComponents(url: Self.base, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "act", value: act)]
            + args.enumerated().map { URLQueryItem(name: "p\($0.offset + 1)", value: $0.element) }
            + named.map { URLQueryItem(name: $0.key, value: $0.value) }
        let url = comps.url!
        let keep = Offline.kept.contains(act), live = Self.liveActs.contains(act)
        // today's timetable differs by day (weekday, Saturday, Sunday, a holiday): kept per day of the week,
        // and reused only on the day it was fetched (a week's copy could be another kind of day: a holiday's)
        let daily = act == "getDailySchedule"
        let key = daily ? Offline.weekdayKey(url) : url
        let data: Data
        if keep, let fresh = Offline.load(for: key, maxAge: daily ? Date().timeIntervalSince(Offline.dayStart()) : Offline.week) {
            // routes, stops and timetables change rarely: the copy from this week, no request at all
            data = fresh
        } else {
            do {
                data = try await fetch(url, live: live)
                if keep { Offline.save(data, for: key) }
            } catch {
                // no signal (or OASA down): the copy saved last time, however old, for answers that don't change by the
                // minute; a timetable only from the same day of the week (yesterday's, Saturday's, showed on a Sunday)
                guard keep, !(error is CancellationError), let saved = Offline.load(for: key) else { throw error }
                data = saved
            }
        }
        // OASA answers `null` (or nothing) when it has no rows, e.g. lines at a terminus: that's an empty list
        let any = try JSONSerialization.jsonObject(with: data.isEmpty ? Data("[]".utf8) : data, options: .fragmentsAllowed)
        return any is NSNull ? [Any]() : any
    }

    /// OASA's answers kept on the phone, for when there's no signal (underground, on the edge of town).
    /// Only the ones that don't change by the minute: routes, stops, timetables, the stops near a place;
    /// never arrivals or bus positions.
    public enum Offline {
        static let kept: Set<String> = ["webGetLines", "webGetMasterLines", "webGetRoutes", "webGetStops", "webRouteDetails",
                                        "webRoutesForStop", "getScheduleDaysMasterline", "getSchedLines", "getDailySchedule"]  // not getClosestStops: one file per place you've stood (offline, the stop list on the phone finds them)
        static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("oasa", isDirectory: true)

        static func file(_ url: URL) -> URL {
            // a short stable name for the request (FNV-1a of its URL)
            var h: UInt64 = 0xcbf29ce484222325
            for b in url.absoluteString.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            return folder.appendingPathComponent(String(h, radix: 36) + ".json")
        }
        static func save(_ data: Data, for url: URL) {
            // OASA sometimes answers null for things that exist: never keep that for a week
            let t = String(decoding: data.prefix(8), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty || t == "null" || t == "[]" || t == "{}" { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file(url), options: .atomic)
        }
        /// The saved copy; with `maxAge`, only if it was saved within that long.
        static func load(for url: URL, maxAge: TimeInterval? = nil) -> Data? {
            let f = file(url)
            if let maxAge {
                guard let at = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                      Date().timeIntervalSince(at) < maxAge else { return nil }
            }
            return try? Data(contentsOf: f)
        }
        static let week: TimeInterval = 7 * 86400

        /// Deletes saved answers not refreshed in 30 days (a line that's gone, an old timetable day): the
        /// folder otherwise only ever grew. Run once a day, off the main thread.
        public static func prune(olderThan age: TimeInterval = 30 * 86400) {
            let key = "oasaCachePruned"
            if let last = UserDefaults.standard.object(forKey: key) as? Date, Date().timeIntervalSince(last) < 86400 { return }
            UserDefaults.standard.set(Date(), forKey: key)
            let fm = FileManager.default
            guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
            for f in files {
                guard let at = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                      Date().timeIntervalSince(at) > age else { continue }
                try? fm.removeItem(at: f)
            }
        }
        static func has(_ url: URL, maxAge: TimeInterval = week) -> Bool { load(for: url, maxAge: maxAge) != nil }
        /// A timetable's key for today's day of the week (Monday's answer is good next Monday, not on Saturday).
        /// The day as OASA counts it: up to 04:00 its "today" is still the day before (see `dayStart`).
        static func weekdayKey(_ url: URL, now: Date = Date()) -> URL {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
            return URL(string: url.absoluteString + "&weekday=\(cal.component(.weekday, from: dayStart(now)))")!
        }
        /// When OASA's day began: 04:00 Athens. Its daily timetable fetched at 1 am on a Sunday can still be
        /// Saturday's; filed as Sunday's, the 810 showed Saturday's 7:50 instead of Sunday's 7:40 all week.
        static func dayStart(_ now: Date = Date()) -> Date {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
            let day = cal.startOfDay(for: now.addingTimeInterval(-OASAClient.dayBeginsHour * 3600))
            return cal.date(byAdding: .hour, value: Int(OASAClient.dayBeginsHour), to: day)!
        }
    }

    private static func rows(_ any: Any) -> [[String: Any]] { any as? [[String: Any]] ?? [] }
    /// A field as text; OASA sends JSON null for missing ones (NSNull, which would print "<null>").
    static func str(_ v: Any?) -> String { opt(v) ?? "" }

    /// A field as text, whether OASA sent it as text or as a number (in November 2026 it switched
    /// codes like LineCode from "1151" to 1151, and every `as? String` came back empty); nil if missing.
    static func opt(_ v: Any?) -> String? {
        guard let v, !(v is NSNull) else { return nil }
        if let s = v as? String { return s.isEmpty ? nil : s }
        if let n = v as? NSNumber {
            let d = n.doubleValue
            return d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : n.stringValue
        }
        return "\(v)"
    }

    /// The stops nearest a point, nearest first.
    public func closestStops(latitude: Double, longitude: Double, limit: Int = 12) async throws -> [Stop] {
        // about 11 m is plenty for the nearest stops: no more of where you are than that goes to OASA
        let lat = String(format: "%.4f", latitude), lon = String(format: "%.4f", longitude)
        let raw = Self.rows(try await call("getClosestStops", [lat, lon]))
        return raw.prefix(limit).compactMap { s in
            guard let lat = Double(Self.str(s["StopLat"])), let lon = Double(Self.str(s["StopLng"])) else { return nil }
            return Stop(id: Self.str(s["StopCode"]), name: Self.str(s["StopDescr"]), nameEnglish: Self.str(s["StopDescrEng"]),
                        street: Self.str(s["StopStreet"]), latitude: lat, longitude: lon)
        }
    }

    /// Official predictions at a stop: (route code, vehicle code, minutes).
    public func stopArrivals(stopID: String) async throws -> [(route: String, vehicle: String, minutes: Int)] {
        // the list, the map's buses and the prediction history all ask: one request between them
        Self.rows(try await Recent.shared.get("arr|" + stopID, for: 8) { try await call("getStopArrivals", [stopID]) }).compactMap { a in
            guard let m = Int(Self.str(a["btime2"])) else { return nil }
            return (Self.str(a["route_code"]), Self.str(a["veh_code"]), m)
        }
    }

    /// No connection (as opposed to OASA answering badly).
    static func offline(_ e: URLError) -> Bool {
        [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost,
         .dataNotAllowed, .internationalRoamingOff, .dnsLookupFailed].contains(e.code)
    }

    /// Every line at a stop with its next official arrivals, soonest first (as get_stop_lines in the Mac app).
    /// `live: false`: the lines only, no arrivals asked (offline, from the routes saved on the phone).
    public func stopLines(stopID: String, live: Bool = true) async throws -> [StopLine] {
        // which lines stop here changes rarely: asked once an hour, not every 15 s
        async let routesCall = Recent.shared.get("routes|" + stopID, for: 3600) {
            let r = try await call("webRoutesForStop", [stopID])
            if Self.rows(r).isEmpty { throw URLError(.zeroByteResource) }  // a null answer isn't kept
            return r
        }
        // lines are worth showing without times when OASA's arrivals call fails, but not when there's no
        // connection: then the lines came from the hour's cache, and an answer with no times at all was
        // saved over the stop's last seen times, so offline the stop came up blank
        let arrivals: [(route: String, vehicle: String, minutes: Int)]
        if !live { arrivals = [] }
        else { do { arrivals = try await stopArrivals(stopID: stopID) }
        catch let e as URLError where Self.offline(e) { throw e }
        catch { arrivals = [] } }
        var routes = Self.rows((try? await routesCall) ?? [Any]())
        if routes.isEmpty {  // OASA sometimes answers null for a stop that has lines: ask once more
            try? await Task.sleep(for: .milliseconds(800))
            routes = Self.rows(try await call("webRoutesForStop", [stopID]))
        }
        var lines: [String: StopLine] = [:]
        for r in routes where Self.str(r["hidden"]) != "1" {
            let id = Self.str(r["LineID"]), code = Self.str(r["RouteCode"])
            guard !id.isEmpty else { continue }
            // a null RouteDescr (NSNull) stopped `??` reaching LineDescr: the line came up nameless
            var ln = lines[id] ?? StopLine(line: id, name: Self.opt(r["RouteDescr"]) ?? Self.str(r["LineDescr"]),
                                           nameEnglish: Self.opt(r["RouteDescrEng"]) ?? Self.str(r["LineDescrEng"]),
                                           lineCode: Self.str(r["LineCode"]), routeCodes: [], arrivalsMinutes: [], vehicles: [])
            if !ln.routeCodes.contains(code) {  // OASA repeats routes
                ln.routeCodes.append(code)
                let type = Self.str(r["RouteType"]).isEmpty ? "1" : Self.str(r["RouteType"])
                ln.routeTypes[code] = type
                // each variant on its own (its own code, name and timetable): the line's first row could be
                // a once-a-day morning variant, and then all day it said "no more buses today"
                let lc = Self.str(r["LineCode"])
                if !lc.isEmpty {
                    var v = ln.variants[lc] ?? StopLine.Variant(name: Self.opt(r["RouteDescr"]) ?? Self.str(r["LineDescr"]),
                                                                nameEnglish: Self.opt(r["RouteDescrEng"]) ?? Self.str(r["LineDescrEng"]), routeTypes: [:])
                    v.routeTypes[code] = type
                    ln.variants[lc] = v
                }
                for a in arrivals where a.route == code {
                    ln.arrivalsMinutes.append(a.minutes)
                    if !a.vehicle.isEmpty { ln.vehicles.append(a.vehicle) }
                }
            }
            lines[id] = ln
        }
        return lines.values
            .map { l -> StopLine in
                // soonest first, each bus with its own minutes: deduping the minutes alone left the bus list
                // in OASA's order, so "the next bus" (alerts, the Watch) could be the wrong one
                var l = l
                // the name: of the variant the next bus is on, else the line's main one (the shortest name:
                // OASA's once-a-day variants add "(TO GOYNARH-PEIRAIAS)"); it was whichever row came first
                let soonest = arrivals.filter { a in l.routeCodes.contains(a.route) }.min { $0.minutes < $1.minutes }
                if let main = soonest.flatMap({ s in l.variants.first { $0.value.routeTypes[s.route] != nil } })
                    ?? l.variants.min(by: { $0.value.name.count < $1.value.name.count }) {
                    l.name = main.value.name; l.nameEnglish = main.value.nameEnglish; l.lineCode = main.key
                }
                let pairs = arrivals.filter { a in l.routeCodes.contains(a.route) }
                    .reduce(into: [(Int, String)]()) { out, a in
                        if a.vehicle.isEmpty || !out.contains(where: { $0.1 == a.vehicle }) { out.append((a.minutes, a.vehicle)) }
                    }
                    .sorted { $0.0 < $1.0 }
                l.arrivalsMinutes = pairs.map(\.0)
                l.vehicles = pairs.map(\.1).filter { !$0.isEmpty }
                return l
            }
            .sorted { ($0.arrivalsMinutes.first ?? .max, $0.line) < ($1.arrivalsMinutes.first ?? .max, $1.line) }
    }
}
