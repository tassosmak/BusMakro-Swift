import Foundation

extension OASAClient {
    /// The whole network on the phone: every line's routes, each route's stops and today's timetable
    /// (routes and stops kept a week, so a later run asks again only for the day's timetable). With it,
    /// any stop in Athens shows scheduled times with no signal, and trips can be planned offline.
    /// Four requests at a time; stops early when `stop()` says so (iOS ending the background time).
    /// Returns how many of the line codes came in whole (routes, every route's stops, the timetable), of how many.
    public func downloadNetwork(stop: @escaping @Sendable () -> Bool = { false }) async -> (done: Int, total: Int) {
        guard let codes = try? await lineCodes() else { return (0, 0) }
        let all = codes.values.flatMap { $0.map(\.code) }
        var done = 0, i = 0
        while i < all.count, !stop(), !Task.isCancelled {
            let batch = all[i..<min(i + 4, all.count)]; i += batch.count
            done += await withTaskGroup(of: Int.self) { g in
                for code in batch {
                    g.addTask {
                        guard let routes = try? await self.call("webGetRoutes", [code]) as? [[String: Any]] else { return 0 }
                        var whole = true
                        for r in routes { if let rc = Self.opt(r["RouteCode"]), (try? await self.routeStops(routeCode: rc)) == nil { whole = false } }
                        if (try? await self.dailySchedule(code: code)) == nil { whole = false }
                        return whole ? 1 : 0
                    }
                }
                return await g.reduce(0, +)
            }
        }
        return (done, all.count)
    }
}

extension OASAClient {
    /// A stop's lines rebuilt from the network saved on the phone (no signal, and the stop never opened
    /// before): each line's codes and routes, keeping the routes that pass the stop. With these the
    /// saved timetables give its scheduled times. Lines whose routes aren't saved are left out.
    public func offlineStopLines(stopID: String, lineIDs: [String]) async -> [StopLine] {
        guard let codes = try? await lineCodes() else { return [] }
        var out: [StopLine] = []
        for id in lineIDs {
            var ln: StopLine?
            for c in codes[id] ?? [] {
                guard let routes = try? await call("webGetRoutes", [c.code]) as? [[String: Any]] else { continue }
                for r in routes {
                    guard let rc = Self.opt(r["RouteCode"]), let stops = try? await routeStops(routeCode: rc),
                          stops.contains(where: { $0.0 == stopID }) else { continue }
                    let type = Self.opt(r["RouteType"]) ?? "1"
                    if ln == nil { ln = StopLine(line: id, name: c.name, nameEnglish: c.nameEnglish, lineCode: c.code, routeCodes: [], arrivalsMinutes: [], vehicles: []) }
                    ln!.routeCodes.append(rc); ln!.routeTypes[rc] = type
                    var v = ln!.variants[c.code] ?? StopLine.Variant(name: c.name, nameEnglish: c.nameEnglish, routeTypes: [:])
                    v.routeTypes[rc] = type
                    ln!.variants[c.code] = v
                }
            }
            if let ln { out.append(ln) }
        }
        return out
    }
}
