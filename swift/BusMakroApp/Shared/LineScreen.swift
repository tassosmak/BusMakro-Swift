import BusMakroKit
import CoreLocation
import Foundation
import SwiftUI

/// The open line's state: made new each time a line opens, so nothing from the last line (or the
/// stop it was opened from) is left behind.
@MainActor @Observable
final class LineScreen {
    /// Refreshes in a row the followed bus was missing from the feed.
    @ObservationIgnored var pinMisses = 0
    var tab: Model.LineTab = .arrivals
    /// The first buses and times aren't in yet (a spinner, not "no bus").
    var loading = false
    var detail: LineDetail?
    /// The route today against its usual one (a diversion, stops not served).
    var routeChange: RouteChange?
    var vehicles: [Vehicle] = []
    /// Trips that should be running by OASA's timetable and plan (faded on the map where no live bus is).
    var planned: [ScheduledBus] = []
    /// OASA's minutes for the selected stop, by bus.
    var official: [String: Int] = [:]
    /// The selected stop (the one the line was opened at, or picked).
    var stop: String?
    var timetable: (line: String, variants: [Timetable])?
    /// Today's runs: departures no bus ran (the missed runs flag).
    var runs: (line: String, runs: LineRuns)?
    /// No route: "not running".
    var missing = false
    var timetableDays: [OASAClient.ScheduleDay] = []
    var timetableDay: String?
    var timetableWeekday = 1
    /// The route variant picked in the Route tab.
    var chosenVariant: String?
    /// The timetable's route (a line code); nil: the busiest.
    var timetableRoute: String?
    /// A missed bus is kept for one refresh: the feed sometimes skips one (it blinked out and back).
    @ObservationIgnored var missedOnce: Set<String> = []
    /// Refreshes the buses every 15 s while the line is open.
    @ObservationIgnored var task: Task<Void, Never>?

    init(stop: String? = nil) { self.stop = stop }

    /// A line's timetable kept after its screen closes, so opening it again shows it at once.
    struct Cached {
        let timetable: (line: String, variants: [Timetable])
        let days: [OASAClient.ScheduleDay], day: String?, weekday: Int
        let runs: (line: String, runs: LineRuns)?
        let at = Date()
        let today = Model.weekdayToday

        /// Still good: the same day, and under 3 hours old (cancelled trips can change in the day).
        var fresh: Bool { today == Model.weekdayToday && Date().timeIntervalSince(at) < 3 * 3600 }

        @MainActor func restore(into s: LineScreen) {
            s.timetable = timetable; s.timetableDays = days; s.timetableDay = day; s.timetableWeekday = weekday
            if s.runs == nil { s.runs = runs }
        }
    }

    /// This screen's timetable, to keep (nil when none was loaded).
    var cached: Cached? {
        timetable.map { Cached(timetable: $0, days: timetableDays, day: timetableDay, weekday: timetableWeekday, runs: runs) }
    }
}

extension Model {
    // MARK: Line view
    /// Open a line, with `stop` selected (from the stop screen). Its buses refresh every 15 s.
    func openLine(_ id: String, at stop: Stop?) {
        // "X95" from a link or Siri is the line filed as "Χ95"
        let id = lines.first { Translit.lineKey($0.id) == Translit.lineKey(id) }?.id ?? id
        if let c = lineScreen.cached { timetableCache[c.timetable.line] = c }  // the line open now, kept first
        screen = .line(id, stop)
        pinned = nil
        // a fresh line state: nothing from the last line, or the stop it was opened from, is left
        // (the stop's copies of the same buses once froze the line's buses on the map)
        let fresh = LineScreen(stop: stop?.id)
        // the buses already on the map from the stop stay put (they vanished and came back)
        fresh.vehicles = stopScreen.buses.filter { $0.line == id }.map(\.vehicle)
        fresh.loading = true
        // a line opened before: its timetable from the cache (fetched once per line, not on every
        // visit), as long as it's from today and under 3 hours old
        if let c = timetableCache[id], c.fresh { c.restore(into: fresh) }
        stopScreen = StopScreen()
        lineScreen = fresh
        renewRoutes()
        lineScreen.task = Task { [weak self] in
            guard let self else { return }
            // the route and the first live buses side by side (one after the other was twice as slow)
            async let live = try? self.transit.live(line: id)
            let detail = try? await self.transit.detail(line: id)
            // switched to another line meanwhile: this one's route must not land on it
            guard !Task.isCancelled, case .line(id, _) = self.screen else { return }
            self.lineScreen.detail = detail
            // no route: "not running" only when we could ask (offline it's just not loaded yet)
            self.lineScreen.missing = self.lineScreen.detail == nil && self.online
            if let now = self.lineScreen.detail {
                // in the background: the usual route, to see whether today's differs
                Task { [transit = self.transit] in
                    let change = await transit.routeChange(line: id, now: now)
                    if case .line(id, _) = self.screen { self.lineScreen.routeChange = change }
                }
            }
            // OASA's own routes the static data lacks (810's morning one to Gounari): added for the Route tab,
            // keyed "!…" so they sort last and are never picked by themselves
            if City.current.isAthens, let now = self.lineScreen.detail {
                Task { [oasa = self.oasa] in
                    if self.lineCodes == nil { self.lineCodes = try? await oasa.lineCodes() }
                    guard (self.lineCodes?[id]?.count ?? 1) > 1, let o = try? await oasa.lineDetail(line: id) else { return }
                    let known = Set(now.variants.values.map(\.stops))
                    let extra = o.variants.filter { !known.contains($0.value.stops) }
                    guard !extra.isEmpty, case .line(id, _) = self.screen, let cur = self.lineScreen.detail else { return }
                    var vs = cur.variants, st = cur.stops
                    for (k, v) in extra { vs["!" + k] = v }
                    for (k, v) in o.stops where st[k] == nil { st[k] = v }
                    self.lineScreen.detail = LineDetail(id: cur.id, variants: vs, stops: st)
                }
            }
            var first = await live
            while !Task.isCancelled, case .line(id, _) = self.screen {
                await self.refreshLine(id, live: first?.vehicles)
                first = nil
                self.lineScreen.loading = false
                try? await Task.sleep(for: .seconds(Style.auditSolid ? 600 : NetHealth.weak ? 30 : 15))  // a weak signal: half as often  // the accessibility audit: one load, no refresh mid-measure
            }
        }
    }

    /// Opened without a stop: of the line's stops near you (within 1.5 km), the nearest one buses
    /// are heading to (the nearest was sometimes a stop where they only drop off), instead of
    /// "choose a stop".
    func pickStopNearYou() {
        guard let d = lineScreen.detail else { return }
        let near = nearestOnLine(from: nil, limit: 8).filter { $0.2 < 1500 }
        lineScreen.stop = (near.first { !LineMath.approaching($0.0, detail: d, live: lineScreen.vehicles, official: [:]).isEmpty } ?? near.first)?.0
    }

    func take(_ live: [Vehicle], line id: String) {
        let ids = Set(live.map(\.id))
        let missed = lineScreen.vehicles.filter { !ids.contains($0.id) && !lineScreen.missedOnce.contains($0.id) }
        lineScreen.missedOnce = Set(missed.map(\.id))
        lineScreen.vehicles = live + missed
        renewRoutes()
        if lineScreen.loading {
            AccessibilityNotification.Announcement(live.isEmpty ? String(localized: "No buses on this line right now")
                                                   : live.count == 1 ? String(localized: "1 bus on this line") : String(localized: "\(live.count) buses on this line")).post()
        }
        lineScreen.loading = false  // buses in: OASA's minutes follow (they kept the spinner up 10 s)
        serviceDown = false; lastUpdated = .now
        checkWatches(line: id, vehicles: live)
        if let p = pendingPin, lineScreen.vehicles.contains(where: { $0.id == p }) { pinned = p; pendingPin = nil }
        // gone: only after three refreshes in a row without it (one gap in the feed unpinned the bus you
        // were tracking, ended its follow and Live Activity, and the tracking button went its own way)
        if let p = pinned, !lineScreen.vehicles.contains(where: { $0.id == p }) {
            lineScreen.pinMisses += 1
            if lineScreen.pinMisses >= 3 { pinned = nil; lineScreen.pinMisses = 0 }
        } else { lineScreen.pinMisses = 0 }
    }

    /// `live`: buses just fetched (opening the line), not asked for again.
    func refreshLine(_ id: String, live: [Vehicle]? = nil) async {
        do {
            if let live { take(live, line: id) } else { take(try await transit.live(line: id).vehicles, line: id) }
            // opened without a stop: chosen as soon as the buses are in, so OASA's times are asked
            // for once, for that stop (picking after them waited on OASA twice: 20-30 s when slow)
            if lineScreen.stop == nil { pickStopNearYou() }
        } catch { failed(error) }
        if let s = lineScreen.stop, City.current.isAthens { lineScreen.official = await oasa.predictions(stopID: s) }
        await refreshPlanned(id)
    }

    /// The line's scheduled buses (OASA's plan) for the map, every refresh: the trips that should be on
    /// the road, each where its plan puts it now, left out where a live bus is within 600 m (that's it).
    func refreshPlanned(_ id: String) async {
        guard Flags.on(.gtfsStopTimes), City.current.isAthens, StopTimes.shared != nil else {
            if !plannedDrawn.isEmpty { plannedDrawn = [:] }; return
        }
        if lineCodes == nil { lineCodes = try? await oasa.lineCodes() }
        let codes = (lineCodes?[id] ?? []).map(\.code)
        let trips = await oasa.scheduledBuses(codes: codes)
        guard case .line(id, _) = screen else { return }
        lineScreen.planned = trips
        let live = lineScreen.vehicles.map { v in drawn[v.id] ?? CLLocationCoordinate2D(latitude: v.latitude, longitude: v.longitude) }
        let soon = Date().addingTimeInterval(15)  // where it will be at the next refresh: it glides there
        var next: [String: CLLocationCoordinate2D] = [:]
        for t in trips {
            guard let p = t.position(at: soon) else { continue }
            if live.contains(where: { Geo.distance($0.latitude, $0.longitude, p.0, p.1) < 600 }) { continue }
            next[t.id] = CLLocationCoordinate2D(latitude: p.0, longitude: p.1)
        }
        if LowPower.shared.on { plannedDrawn = next } else { withAnimation(.linear(duration: 15)) { plannedDrawn = next } }
    }

    /// Today, 1 Monday … 7 Sunday (in Athens).
    nonisolated static var weekdayToday: Int {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        return (cal.component(.weekday, from: Date()) + 5) % 7 + 1
    }

    /// The open line's timetable for a day of the week (today at first; fetched once per line).
    /// Each weekday gets the kind of day OASA files it under: most lines have one for Monday to
    /// Friday, Saturday and Sunday; some have their own Friday, Wednesday, Monday to Thursday…
    func loadTimetable(weekday: Int? = nil) async {
        guard case .line(let id, _) = screen, weekday != nil || lineScreen.timetable?.line != id else { return }
        lineScreen.timetableWeekday = weekday ?? Self.weekdayToday
        if Flags.on(.missedRuns), !City.current.isCityBus, lineScreen.runs?.line != id {
            Task { [weak self] in
                guard let r = try? await TransitClient().runs(line: id) else { return }
                if case .line(id, _) = self?.screen { self?.lineScreen.runs = (id, r) }
            }
        }
        if !City.current.isAthens {
            // its server's timetable for the date of the chosen weekday (this week, from today)
            var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
            let ahead = ((lineScreen.timetableWeekday - Self.weekdayToday) + 7) % 7
            let date = cal.date(byAdding: .day, value: ahead, to: Date()) ?? Date()
            lineScreen.timetableDays = []; lineScreen.timetableDay = nil
            if weekday != nil { lineScreen.timetable = nil }
            let out = (try? await (City.current.isCityBus ? CityBusClient.shared.timetable(line: id, on: date)
                                                           : ThessClient().timetable(line: id, on: date))) ?? []
            if case .line(id, _) = screen { lineScreen.timetable = (id, out) }
            return
        }
        let day: String? = weekday == nil ? nil : OASAClient.day(for: weekday!, in: lineScreen.timetableDays)?.code
        if lineCodes == nil { lineCodes = try? await oasa.lineCodes() }
        if masterCodes == nil { masterCodes = try? await oasa.masterCodes() }
        let variants = lineCodes?[id] ?? []
        if day == nil {
            lineScreen.timetableDays = []
            lineScreen.timetableDay = nil
            // the kinds of day from the line's main variant (the shortest name), not a once-a-day one listed first
            for v in variants.sorted(by: { $0.name.count < $1.name.count }) {
                guard let days = try? await oasa.scheduleDays(code: v.code), !days.isEmpty else { continue }
                lineScreen.timetableDays = days
                lineScreen.timetableDay = (OASAClient.day(for: Self.weekdayToday, in: days) ?? days[0]).code
                break
            }
        } else {
            if day == lineScreen.timetableDay { return }  // another weekday with the same timetable
            lineScreen.timetableDay = day
            lineScreen.timetable = nil
        }
        // today: OASA's schedule for today, which leaves out trips cancelled for the day (218's 13:30 on
        // a Saturday was in the weekly timetable but not running); other days: that kind of day's timetable
        var out: [Timetable] = []
        if lineScreen.timetableWeekday == Self.weekdayToday {
            out = await oasa.timetable(line: id, codes: lineCodes ?? [:])
        }
        // OASA ignores the master code (any value gives the same timetable); many lines (810) have none
        if !out.isEmpty {
        } else if let kind = lineScreen.timetableDay {
            let master = masterCodes?[id] ?? "0"
            for v in variants {
                if let d = try? await oasa.schedule(master: master, dayKind: kind, code: v.code), !(d.go.isEmpty && d.come.isEmpty) {
                    out.append(Timetable(code: v.code, name: v.name, nameEnglish: v.nameEnglish, go: d.go, come: d.come))
                }
            }
            out.sort { $0.go.count + $0.come.count > $1.go.count + $1.come.count }
        } else {
            out = await oasa.timetable(line: id, codes: lineCodes ?? [:])
        }
        // every route listed, even one with no departures that day (it said nothing at all about it)
        let have = Set(out.map(\.code))
        out += variants.filter { !have.contains($0.code) }.map { Timetable(code: $0.code, name: $0.name, nameEnglish: $0.nameEnglish, go: [], come: []) }
        if case .line(id, _) = screen, lineScreen.timetableDay == (day ?? lineScreen.timetableDay) { lineScreen.timetable = (id, out) }
    }

    /// Today's departures among `times` that no bus ran (empty on another day, or without the feed).
    func missed(_ times: [Date]) -> Set<Date> {
        guard Flags.on(.missedRuns), timetableIsToday, case .line(let id, _) = screen, let r = lineScreen.runs, r.line == id else { return [] }
        return r.runs.missed(times)
    }

    /// Whether the chosen day is today (only then is there a "next" departure).
    var timetableIsToday: Bool { lineScreen.timetableWeekday == Self.weekdayToday }

    /// The line's stops nearest you (or the map's centre without a fix): (stop id, info, metres).
    func nearestOnLine(from c: CLLocationCoordinate2D?, limit: Int = 6) -> [(String, LineDetail.StopInfo, Double)] {
        guard let d = lineScreen.detail, let c = c ?? userLocation else { return [] }
        return d.stops.map { ($0.key, $0.value, Geo.distance(c.latitude, c.longitude, $0.value.lat, $0.value.lon)) }
            .sorted { $0.2 < $1.2 }.prefix(limit).map { $0 }
    }

    func closeLine() {
        lineScreen = LineScreen(); plannedDrawn = [:]
        pinned = nil
        if case .line(_, let stop?) = screen { open(stop) } else { screen = .home }
    }

    /// The route variant on screen: the one serving the selected stop with the most buses.
    var variantID: String? {
        if let c = lineScreen.chosenVariant, lineScreen.detail?.variants[c] != nil { return c }  // picked in the Route tab
        return lineScreen.detail.flatMap { LineMath.variant(for: $0, stop: lineScreen.stop, live: lineScreen.vehicles) }
    }

    var approaching: [Approaching] {
        _ = approachingStamp  // views follow this, not the positions moving every second
        guard let d = lineScreen.detail, let s = lineScreen.stop else { return [] }
        // from where each bus is drawn, not its last fix: a bus seen passing stops counts them down
        let now = Date()
        let here = lineScreen.vehicles.map { v in drawnNow[v.id].map { v.moved(to: $0.latitude, $0.longitude, at: now) } ?? v }
        return LineMath.approaching(s, detail: d, live: here, official: lineScreen.official, now: now)
    }

    /// A bus on the map, for VoiceOver: "in 3 minutes to Syntagma, 2 stops away" (or how old its position is).
    func spokenArrival(of v: Vehicle) -> String {
        var parts: [String?] = []
        if let a = approaching.first(where: { $0.vehicle.id == v.id }) {
            let stop = lineScreen.stop.flatMap { lineScreen.detail?.stops[$0] }.map { Names.place($0.name, "") }
            parts.append(a.seconds < 20 ? String(localized: "Due now") : String(localized: "in \(Speak.minutes(Int(a.seconds) / 60))"))
            parts.append(stop.map { String(localized: "to \($0)") })
            parts.append(Speak.stops(a.stopsAway))
        }
        if let at = v.positionAt, Date().timeIntervalSince(at) > 120 {
            parts.append(String(localized: "position from \(Speak.minutes(Int(Date().timeIntervalSince(at) / 60))) ago"))
        }
        if pinned == v.id { parts.append(String(localized: "following")) }
        return Speak.join(parts)
    }

}
