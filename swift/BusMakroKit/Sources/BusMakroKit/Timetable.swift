import Foundation

/// Today's departures of one OASA variant of a line, from each end ("go" from the start, "come" back).
public struct Timetable: Sendable, Identifiable {
    public var id: String { code }
    public let code: String
    public let name: String
    public let nameEnglish: String
    public let go: [Date]
    public let come: [Date]

    public init(code: String, name: String, nameEnglish: String, go: [Date], come: [Date]) {
        self.code = code; self.name = name; self.nameEnglish = nameEnglish; self.go = go; self.come = come
    }
}

extension OASAClient {
    public static let athens = TimeZone(identifier: "Europe/Athens")!

    /// Every line's OASA codes (a line can have several variants, each with its own timetable).
    public func lineCodes() async throws -> [String: [(code: String, name: String, nameEnglish: String)]] {
        var out: [String: [(code: String, name: String, nameEnglish: String)]] = [:]
        for l in (try await call("webGetLines")) as? [[String: Any]] ?? [] {
            guard let id = OASAClient.opt(l["LineID"]), let code = OASAClient.opt(l["LineCode"]) else { continue }
            out[id, default: []].append((code, OASAClient.opt(l["LineDescr"]) ?? "", OASAClient.opt(l["LineDescrEng"]) ?? ""))
        }
        return out
    }

    /// The hour OASA's day begins: before it, its "today" is still yesterday.
    static let dayBeginsHour: Double = 4

    /// Today's timetable of one variant (`line_code`). In a "go" row `sde_start1` is the outbound
    /// departure, in a "come" row `sde_start2` the return one (as oasa/schedule.py).
    /// For another day than today (a trip planned for tomorrow), or in the small hours when OASA's daily
    /// answer is still yesterday's, that day's own kind of timetable (Sunday's on a Sunday).
    public func dailySchedule(code: String, day: Date = Date()) async throws -> (go: [Date], come: [Date]) {
        var athens = Calendar(identifier: .gregorian); athens.timeZone = Self.athens
        let now = Date()
        if !athens.isDate(day, inSameDayAs: now) || Double(athens.component(.hour, from: now)) < Self.dayBeginsHour,
           let days = try? await scheduleDays(code: code), !days.isEmpty {
            // a route with no timetable for that kind of day (the 810's Gounari run on a Sunday) has no trips
            guard let kind = Self.day(for: (athens.component(.weekday, from: day) + 5) % 7 + 1, in: days)?.code else { return ([], []) }
            if let s = try? await schedule(master: "0", dayKind: kind, code: code, on: day) { return s }
        }
        let raw = try await call("getDailySchedule", named: ["line_code": code]) as? [String: Any] ?? [:]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Self.athens
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"; fmt.timeZone = Self.athens
        func times(_ key: String, _ field: String) -> [Date] {
            let rows = raw[key] as? [[String: Any]] ?? []
            let set = Set(rows.compactMap { r -> Date? in
                guard let s = OASAClient.opt(r[field]), let t = fmt.date(from: s) else { return nil }
                let hm = cal.dateComponents([.hour, .minute, .second], from: t)
                return cal.date(bySettingHour: hm.hour!, minute: hm.minute!, second: hm.second!, of: day)
            })
            return set.sorted()
        }
        return (times("go", "sde_start1"), times("come", "sde_start2"))
    }

    /// A kind of day a line has its own timetable for (OASA: "WINTER DAILY", "WINTER SATURDAY", …).
    public struct ScheduleDay: Sendable, Hashable, Identifiable {
        public var id: String { code }
        public let code: String
        public let name: String
        public let nameEnglish: String
        /// 1 Monday … 7 Sunday: the weekdays this kind of day covers, from its name ("WINTER DAILY",
        /// "WINTER FRIDAY", "WINTER MONDAY TO THURSDAY", "WINTER ALL DAYS EXCEPT SUNDAY", …).
        public var weekdays: Set<Int> {
            let n = nameEnglish.uppercased()
            let names = ["MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY"]
            if n.contains("ALL DAYS EXCEPT SUNDAY") { return Set(1...6) }
            if n.contains("ALL DAYS") { return Set(1...7) }
            if n.contains("DAILY") { return Set(1...5) }
            let found = names.enumerated().filter { n.contains($0.element) }.map { $0.offset + 1 }
            if n.contains(" TO "), found.count == 2 { return Set(found[0]...found[1]) }
            return found.isEmpty ? Set(1...5) : Set(found)
        }
    }

    /// The kind of day that applies on a weekday (1 Monday … 7 Sunday): the most specific one
    /// (a line's own "FRIDAY" before its "DAILY").
    public static func day(for weekday: Int, in days: [ScheduleDay]) -> ScheduleDay? {
        days.filter { $0.weekdays.contains(weekday) }.min { $0.weekdays.count < $1.weekdays.count }
    }

    /// Every line's master line code (what the per-day timetables are filed under).
    public func masterCodes() async throws -> [String: String] {
        var out: [String: String] = [:]
        for m in (try await call("webGetMasterLines")) as? [[String: Any]] ?? [] {
            if let id = OASAClient.opt(m["ml_id"]), let ml = OASAClient.opt(m["ml_code"]), out[id] == nil { out[id] = ml }
        }
        return out
    }

    /// The kinds of day a variant has timetables for.
    public func scheduleDays(code: String) async throws -> [ScheduleDay] {
        ((try await call("getScheduleDaysMasterline", [code])) as? [[String: Any]] ?? []).compactMap { r in
            guard let c = OASAClient.opt(r["sdc_code"]) else { return nil }
            return ScheduleDay(code: c, name: OASAClient.opt(r["sdc_descr"]) ?? "", nameEnglish: OASAClient.opt(r["sdc_descr_eng"]) ?? "")
        }
    }

    /// One kind of day's timetable of a variant, as times on `day` (go from the start, come back).
    public func schedule(master: String, dayKind: String, code: String, on day: Date = Date()) async throws -> (go: [Date], come: [Date]) {
        let raw = try await call("getSchedLines", [master, dayKind, code]) as? [String: Any] ?? [:]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Self.athens
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"; fmt.timeZone = Self.athens
        func times(_ key: String, _ field: String) -> [Date] {
            let rows = raw[key] as? [[String: Any]] ?? []
            return Set(rows.compactMap { r -> Date? in
                guard let s = OASAClient.opt(r[field]), let t = fmt.date(from: s) else { return nil }
                let hm = cal.dateComponents([.hour, .minute], from: t)
                return cal.date(bySettingHour: hm.hour!, minute: hm.minute!, second: 0, of: day)
            }).sorted()
        }
        return (times("go", "sde_start1"), times("come", "sde_start2"))
    }

    /// The whole of today's timetable for a line, busiest variant first (variants with no trips left out).
    public func timetable(line: String, codes: [String: [(code: String, name: String, nameEnglish: String)]]) async -> [Timetable] {
        var out: [Timetable] = []
        for v in codes[line] ?? [] {
            if let d = try? await dailySchedule(code: v.code), !(d.go.isEmpty && d.come.isEmpty) {
                out.append(Timetable(code: v.code, name: v.name, nameEnglish: v.nameEnglish, go: d.go, come: d.come))
            }
        }
        return out.sorted { $0.go.count + $0.come.count > $1.go.count + $1.come.count }
    }
}

extension OASAClient {
    static let pace = 3.2            // m/s: real average bus pace incl. stops and lights (measured on line 810)
    static let departedSlack = 180.0 // a departure this late, with no bus live yet, is still "about to leave"

    /// A route's stops in order: (stop code, latitude, longitude).
    public func routeStops(routeCode: String) async throws -> [(String, Double, Double)] {
        let rows = (try await call("webGetStops", [routeCode])) as? [[String: Any]] ?? []
        return rows.sorted { Int(Self.str($0["RouteStopOrder"])) ?? 0 < Int(Self.str($1["RouteStopOrder"])) ?? 0 }
            .compactMap { r in
                guard let lat = Double(Self.str(r["StopLat"])), let lon = Double(Self.str(r["StopLng"])) else { return nil }
                return (Self.str(r["StopCode"]), lat, lon)
            }
    }

    /// The next timetabled arrival of a line at a stop: next departure from its start + the distance
    /// along the route at a realistic pace (as oasa/schedule.py). Nil when nothing more runs today.
    public func scheduledArrival(lineCode: String, routeTypes: [String: String], stopID: String, now: Date = Date(),
                                 schedule: (go: [Date], come: [Date])? = nil) async -> Scheduled? {
        await scheduledArrivalRead(lineCode: lineCode, routeTypes: routeTypes, stopID: stopID, now: now, schedule: schedule) ?? nil
    }

    /// nil: couldn't be read (the timetable or none of the routes' stops); .some(nil): read, none left.
    func scheduledArrivalRead(lineCode: String, routeTypes: [String: String], stopID: String, now: Date,
                              schedule: (go: [Date], come: [Date])? = nil) async -> Scheduled?? {
        guard let sched = if let schedule { schedule } else { try? await dailySchedule(code: lineCode, day: now) } else { return nil }
        var best: Scheduled?, readAny = false
        for (code, type) in routeTypes {
            guard let stops = try? await routeStops(routeCode: code) else { continue }
            readAny = true
            guard let i = stops.firstIndex(where: { $0.0 == stopID }) else { continue }
            var metres = 0.0
            for k in 0..<i { metres += Geo.distance(stops[k].1, stops[k].2, stops[k + 1].1, stops[k + 1].2) }
            let travel = metres / Self.pace
            let deps = type == "2" ? sched.come : sched.go
            for dep in deps where dep >= now.addingTimeInterval(-Self.departedSlack) {
                let arrive = max(dep.addingTimeInterval(travel), now)
                if best == nil || arrive < best!.arrive { best = Scheduled(depart: dep, arrive: arrive, last: dep == deps.last) }
                break
            }
        }
        return readAny || routeTypes.isEmpty ? .some(best) : nil
    }

    /// The next timetabled arrival over all of a line's variants at a stop, and the variant it's on.
    public func scheduledArrival(_ l: StopLine, stopID: String, now: Date = Date()) async -> (Scheduled, code: String)? {
        await scheduleLookup(l, stopID: stopID, now: now).found
    }

    /// As `scheduledArrival`, and whether the timetable couldn't be read at all (no signal, OASA
    /// down): then nothing found means "don't know", not "no more buses today".
    public func scheduleLookup(_ l: StopLine, stopID: String, now: Date = Date()) async -> (found: (Scheduled, code: String)?, unknown: Bool) {
        let all = l.variants.isEmpty ? [l.lineCode: StopLine.Variant(name: l.name, nameEnglish: l.nameEnglish, routeTypes: l.routeTypes)] : l.variants
        return await withTaskGroup(of: (Scheduled, String)??.self) { g in
            for (code, v) in all where !code.isEmpty {
                g.addTask {
                    // nil: unreadable; .some(nil): read, nothing left
                    guard let r = await self.scheduledArrivalRead(lineCode: code, routeTypes: v.routeTypes, stopID: stopID, now: now) else { return nil }
                    return .some(r.map { ($0, code) })
                }
            }
            var best: (Scheduled, String)?, read = false
            for await r in g {
                guard let r else { continue }
                read = true
                if let r, best == nil || r.0.arrive < best!.0.arrive { best = r }
            }
            // "last" only when no variant has another after it
            if var b = best, b.0.last, all.count > 1 { b.0.last = false; best = b }
            return (best.map { ($0.0, code: $0.1) }, best == nil && !read)
        }
    }

    /// The last timetabled bus of the day at a stop, over all of a line's variants (nil: none left, or unreadable).
    public func lastArrival(_ l: StopLine, stopID: String, now: Date = Date()) async -> Date? {
        let all = l.variants.isEmpty ? [l.lineCode: l.routeTypes] : l.variants.mapValues(\.routeTypes)
        var best: Date?
        for (code, types) in all where !code.isEmpty {
            guard let sched = try? await dailySchedule(code: code, day: now) else { continue }
            for (rc, type) in types {
                guard let stops = try? await routeStops(routeCode: rc), let i = stops.firstIndex(where: { $0.0 == stopID }) else { continue }
                var metres = 0.0
                for k in 0..<i { metres += Geo.distance(stops[k].1, stops[k].2, stops[k + 1].1, stops[k + 1].2) }
                guard let dep = (type == "2" ? sched.come : sched.go).last else { continue }
                let arrive = dep.addingTimeInterval(metres / Self.pace)
                if arrive > now, best.map({ arrive > $0 }) ?? true { best = arrive }
            }
        }
        return best
    }

    /// Departures left today over all of a line's variants.
    public func departuresLeft(_ l: StopLine, stopID: String, now: Date = Date()) async -> Int? {
        let all = l.variants.isEmpty ? [l.lineCode: l.routeTypes] : l.variants.mapValues(\.routeTypes)
        var total: Int?
        for (code, types) in all where !code.isEmpty {
            if let n = await departuresLeft(lineCode: code, routeTypes: types, stopID: stopID, now: now) { total = (total ?? 0) + n }
        }
        return total
    }

    /// How many more departures today head past a stop (nil: the timetable couldn't be read).
    /// 0 while a bus is on the road means that bus is the last one.
    public func departuresLeft(lineCode: String, routeTypes: [String: String], stopID: String, now: Date = Date()) async -> Int? {
        guard let sched = try? await dailySchedule(code: lineCode, day: now) else { return nil }
        var left = 0, found = false
        for (code, type) in routeTypes {
            guard let stops = try? await routeStops(routeCode: code), stops.contains(where: { $0.0 == stopID }) else { continue }
            found = true
            left += (type == "2" ? sched.come : sched.go).filter { $0 > now }.count
        }
        return found ? left : nil
    }
}
