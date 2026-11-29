import BusMakroKit
import CoreLocation
import Foundation
import SwiftUI

/// The open stop's state: made new each time a stop opens, so nothing from the last one is left.
@MainActor @Observable
final class StopScreen {
    var lines: [StopLine]?
    /// The times are the saved ones from then (offline), not live.
    var savedAt: Date?
    /// The last refresh failed (a weak signal can look "online" to the phone while nothing gets through).
    var loadFailed = false
    /// The lines were rebuilt from the saved network once already (not again on every failed retry).
    @ObservationIgnored var rebuilt = false
    /// The buses heading to the stop, with their line (shown on the map, labelled).
    var buses: [(vehicle: Vehicle, line: String)] = []
    /// Buses kept from an earlier refresh because the live feed didn't answer (drawn faded).
    var staleBuses: Set<String> = []
    /// Lines whose next bus OASA predicts isn't on the live map: it may never come (a "ghost").
    var unseen: Set<String> = []
    /// How many refreshes in a row each line's next bus has been missing from the feed.
    @ObservationIgnored var missingStreak: [String: Int] = [:]
    /// "Was this right?": the bus that just came, while you were waiting here (asked once).
    var askAbout: (line: String, vehicle: String, shown: Int?)?
    /// The buses due here at the last refresh (vehicle → line), and what each said when you opened the stop.
    @ObservationIgnored var due: [String: String] = [:]
    @ObservationIgnored var firstShown: [String: Int] = [:]
    @ObservationIgnored var asked: Set<String> = []
    @ObservationIgnored let openedAt = Date()
    /// Refreshes every 15 s while the stop is open.
    @ObservationIgnored var task: Task<Void, Never>?
}

extension Model {
    /// Show a stop at once (the tap must feel instant), then load its lines.
    func open(_ stop: Stop) {
        // the same animation as going back (opening had none: the panel jumped)
        withAnimation { screen = .stop(stop) }
        // a fresh stop state (and no line's buses left driving on the map)
        stopScreen = StopScreen()
        lineScreen = LineScreen(); plannedDrawn = [:]
        renewRoutes()
        // the last times seen here (if recent) show at once, marked, until live ones arrive
        if let saved = ArrivalCache.load(stop: stop.id), saved.at.timeIntervalSinceNow > -600 {
            stopScreen.lines = saved.lines; stopScreen.savedAt = saved.at
        }
        Commutes.note(stop)  // the same stop at the same time on weekdays becomes "your usual"
        recents = [stop] + recents.filter { $0.id != stop.id }
        recents = Array(recents.prefix(6))
        Model.saveStops(recents, "recents")
        stopScreen.task = Task { [weak self] in  // refresh every 15 s while the stop is open, like the Mac app
            var misses = 0
            while let self, !Task.isCancelled, case .stop(let s) = self.screen, s.id == stop.id {
                await self.loadStopLines(stop)
                // a failed refresh is tried again soon (2 s, then 5 s), not after the usual 15 s
                misses = self.stopScreen.loadFailed ? misses + 1 : 0
                let wait: Double = misses == 1 ? 2 : misses == 2 ? 5 : NetHealth.weak ? 30 : 15  // a weak signal: half as often
                try? await Task.sleep(for: .seconds(Style.auditSolid ? 600 : wait))  // the accessibility audit: one load, no refresh mid-measure
            }
        }
    }

    func loadStopLines(_ stop: Stop) async {
        do {
            let fresh = try await Model.stopLines(stop.id, names: lineNames)
            guard case .stop(let s) = screen, s.id == stop.id else { return }
            if !City.current.isAthens {
                // the server's arrivals already have the scheduled times and delays
                stopScreen.lines = fresh
                serviceDown = false; lastUpdated = .now; stopScreen.savedAt = nil; stopScreen.loadFailed = false
                ArrivalCache.save(stop: stop.id, fresh)
                await loadStopBuses(fresh)
                return
            }
            // keep the timetable estimates already found (they don't change every 15 s)
            let known = Dictionary((stopScreen.lines ?? []).compactMap { l in l.scheduled.map { (l.line, $0) } }, uniquingKeysWith: { a, _ in a })
            let lastLive = Set((stopScreen.lines ?? []).filter(\.lastToday).map(\.line))
            stopScreen.lines = fresh.map { var l = $0; if l.arrivalsMinutes.isEmpty { l.scheduled = known[l.line] } else { l.lastToday = lastLive.contains(l.line) }; return l }
            serviceDown = false; lastUpdated = .now; stopScreen.savedAt = nil; stopScreen.loadFailed = false
            ArrivalCache.save(stop: stop.id, fresh)
            noteArrivals(fresh)
            Task { [oasa] in await oasa.observe(stop: stop.id, lines: fresh) }  // learn (History)
            async let buses: Void = loadStopBuses(fresh)
            let unread = (stopScreen.lines ?? []).contains { $0.arrivalsMinutes.isEmpty && $0.scheduled == nil && $0.timetableUnknown }
            if known.isEmpty || unread { await addSchedules(stop: stop.id) }
            await buses
        } catch {
            failed(error)
            guard case .stop(let s) = screen, s.id == stop.id else { return }
            stopScreen.loadFailed = true
            // offline: what was last seen here, with when (only until live times come back)
            if stopScreen.lines?.isEmpty ?? true || stopScreen.savedAt != nil, let saved = ArrivalCache.load(stop: stop.id) {
                // saved lines with no bus on the road: unknown now, not "no more buses today"
                // what this screen already worked out (codes, timetable times) carried over: each retry
                // reloaded the saved lines bare, and the times found a moment ago flickered back to "unavailable"
                let prev = Dictionary((stopScreen.lines ?? []).map { ($0.line, $0) }, uniquingKeysWith: { a, _ in a })
                stopScreen.lines = saved.lines.map {
                    var l = $0
                    if let p = prev[l.line] {
                        if l.lineCode.isEmpty, !p.lineCode.isEmpty { l.lineCode = p.lineCode; l.routeCodes = p.routeCodes; l.routeTypes = p.routeTypes; l.variants = p.variants }
                        if l.arrivalsMinutes.isEmpty { l.scheduled = p.scheduled; l.timetableUnknown = p.timetableUnknown && p.scheduled == nil }
                    }
                    if l.arrivalsMinutes.isEmpty && l.scheduled == nil && prev[l.line] == nil { l.timetableUnknown = true }
                    return l
                }
                stopScreen.savedAt = saved.at
            }
            // the lines' codes and routes from the network saved on the phone (saved times older than this
            // update have none), so the saved timetables can say when the next bus is due
            if City.current.isAthens, !stopScreen.rebuilt, stopScreen.lines?.contains(where: { $0.lineCode.isEmpty }) ?? true {
                let ids = stopIndex?.stops[stop.id]?.lines ?? (stopScreen.lines ?? []).map(\.line)
                let rebuilt = await oasa.offlineStopLines(stopID: stop.id, lineIDs: ids)
                guard case .stop(let s) = screen, s.id == stop.id else { return }
                stopScreen.rebuilt = !rebuilt.isEmpty  // found nothing (the saved data not in yet): tried again next time
                let byID = Dictionary(rebuilt.map { ($0.line, $0) }, uniquingKeysWith: { a, _ in a })
                if let shown = stopScreen.lines, !shown.isEmpty {
                    stopScreen.lines = shown.map { l0 in
                        guard l0.lineCode.isEmpty, let r = byID[l0.line] else { return l0 }
                        var l = l0; l.lineCode = r.lineCode; l.routeCodes = r.routeCodes; l.routeTypes = r.routeTypes; l.variants = r.variants
                        return l
                    }
                } else if !rebuilt.isEmpty {
                    stopScreen.lines = rebuilt.map { var l = $0; l.timetableUnknown = true; return l }
                }
            }
            if stopScreen.lines == nil { stopScreen.lines = [] }  // don't stay on "Loading…"
            // the timetables saved on the phone may still answer (they don't need a signal)
            // only lines still without a time (or whose time has passed): not every line on every retry
            if stopScreen.lines?.contains(where: { $0.arrivalsMinutes.isEmpty && ($0.timetableUnknown || ($0.scheduled.map { $0.arrive < .now } ?? false)) }) == true {
                await addSchedules(stop: stop.id)
            }
        }
    }

    /// A bus that was due here and is gone from the predictions has come: ask whether its time was
    /// right, if you've waited here a couple of minutes (so you saw it).
    private func noteArrivals(_ fresh: [StopLine]) {
        let s = stopScreen
        for l in fresh { for (i, v) in l.vehicles.enumerated() where s.firstShown[v] == nil && i < l.arrivalsMinutes.count { s.firstShown[v] = l.arrivalsMinutes[i] } }
        let still = Set(fresh.flatMap(\.vehicles))
        if s.askAbout == nil, Date().timeIntervalSince(s.openedAt) > 120,
           let (v, line) = s.due.first(where: { !still.contains($0.key) && !s.asked.contains($0.key) }) {
            s.asked.insert(v)
            withAnimation(.snappy) { s.askAbout = (line, v, s.firstShown[v]) }
        }
        s.due = Dictionary(fresh.compactMap { l in (l.arrivalsMinutes.first ?? 99) <= 1 ? l.vehicles.first.map { ($0, l.line) } : nil },
                           uniquingKeysWith: { a, _ in a })
    }

    /// The answer to "was this right?" (nil: not now).
    func answerFeedback(_ good: Bool?, stop: Stop) {
        guard let a = stopScreen.askAbout else { return }
        if let good {
            ArrivalFeedback.record(.init(line: a.line, stop: stop.id, at: .now, good: good, shownMinutes: a.shown,
                                         waitedMinutes: Int(Date().timeIntervalSince(stopScreen.openedAt) / 60)))
        }
        withAnimation(.snappy) { stopScreen.askAbout = nil }
    }

    /// The buses heading to the open stop, with their line (shown on the map, labelled).
    func loadStopBuses(_ lines: [StopLine]) async {
        var out: [(vehicle: Vehicle, line: String)] = [], unseen: Set<String> = [], dropped: Set<String> = []
        await withTaskGroup(of: ([(vehicle: Vehicle, line: String)], String?, String?).self) { group in
            for l in lines where !l.vehicles.isEmpty {
                group.addTask { [transit] in
                    // nil: the feed couldn't be had (then nothing is said about ghosts)
                    guard let live = (try? await transit.live(line: l.line))?.vehicles else { return ([], nil, l.line) }
                    let found = live.filter { l.vehicles.contains($0.id) }.map { ($0, l.line) }
                    // the soonest bus OASA predicts missing from the feed, counted only when it should be on
                    // the road by now (due in 3 to 15 minutes: further off it may not have left its
                    // terminus) and the feed does have another of the buses OASA predicts here (so the
                    // two name buses the same way; for many lines they don't, and it showed everywhere)
                    let m = l.arrivalsMinutes.first ?? 0
                    let comparable = l.vehicles.dropFirst().contains { v in live.contains { $0.id == v } }
                    let ghost = comparable && (3...15).contains(m) && !live.contains { $0.id == l.vehicles.first }
                    return (found, ghost ? l.line : nil, nil)
                }
            }
            for await (found, ghost, failed) in group { out += found; if let ghost { unseen.insert(ghost) }; if let failed { dropped.insert(failed) } }
        }
        // the feed didn't answer for a line: its buses stay where they were last seen, faded, instead of vanishing
        let still = Set(lines.flatMap(\.vehicles))
        let kept = stopScreen.buses.filter { dropped.contains($0.line) && still.contains($0.vehicle.id) }
        out += kept
        // only after two refreshes in a row (one gap in the feed isn't a ghost)
        let s = stopScreen
        for l in lines { s.missingStreak[l.line] = unseen.contains(l.line) ? (s.missingStreak[l.line] ?? 0) + 1 : 0 }
        unseen = unseen.filter { (s.missingStreak[$0] ?? 0) >= 2 }
        if case .stop = screen {
            stopScreen.buses = out
            stopScreen.staleBuses = Set(kept.map(\.vehicle.id))
            stopScreen.unseen = unseen
            renewRoutes()  // every refresh: the new fixes' roads (old ones pulled buses back to their old road)
        }
    }

    /// Lines with no bus on the road get the timetable's next arrival (fetched side by side).
    func addSchedules(stop: String) async {
        guard let lines = stopScreen.lines else { return }
        let idle = lines.filter { $0.arrivalsMinutes.isEmpty && !$0.lineCode.isEmpty }
        // every variant of a line (810's morning one has its own code): the soonest, and its name shown
        var unknown: Set<String> = []
        let found = await withTaskGroup(of: (String, (found: (Scheduled, code: String)?, unknown: Bool)).self) { group in
            for l in idle {
                group.addTask { [oasa] in (l.line, await oasa.scheduleLookup(l, stopID: stop)) }
            }
            var out: [String: (Scheduled, code: String)] = [:]
            for await (id, s) in group { if let f = s.found { out[id] = f } else if s.unknown { unknown.insert(id) } }
            return out
        }
        // in the evening: a bus on the road with no more departures behind it is the last one today
        var lastLive: Set<String> = []
        var cal = Calendar(identifier: .gregorian); cal.timeZone = OASAClient.athens
        let hour = cal.component(.hour, from: Date())
        if hour >= 19 || hour < 3 {
            let live = lines.filter { $0.arrivalsMinutes.count == 1 && !$0.lineCode.isEmpty }
            lastLive = await withTaskGroup(of: String?.self) { group in
                for l in live {
                    group.addTask { [oasa] in await oasa.departuresLeft(l, stopID: stop) == 0 ? l.line : nil }
                }
                var out: Set<String> = []
                for await id in group { if let id { out.insert(id) } }
                return out
            }
        }
        guard case .stop(let s) = screen, s.id == stop else { return }
        stopScreen.lines = lines.map { l0 in
            var l = l0
            l.scheduled = found[l.line]?.0; l.lastToday = lastLive.contains(l.line)
            // looked up now: what that found; not looked up (no code, e.g. saved offline): as it was
            if idle.contains(where: { $0.line == l.line }) { l.timetableUnknown = unknown.contains(l.line) }
            if let code = found[l.line]?.code, let v = l.variants[code] { l.name = v.name; l.nameEnglish = v.nameEnglish; l.lineCode = code }
            return l
        }
            .sorted { a, b in
                let ta = a.arrivalsMinutes.first.map { Double($0) * 60 } ?? a.scheduled.map { $0.arrive.timeIntervalSinceNow } ?? .infinity
                let tb = b.arrivalsMinutes.first.map { Double($0) * 60 } ?? b.scheduled.map { $0.arrive.timeIntervalSinceNow } ?? .infinity
                return ta < tb
            }
    }

}
