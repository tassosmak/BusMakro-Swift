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
    /// The buses heading to the stop, with their line (shown on the map, labelled).
    var buses: [(vehicle: Vehicle, line: String)] = []
    /// Lines whose next bus OASA predicts isn't on the live map: it may never come (a "ghost").
    var unseen: Set<String> = []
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
        lineScreen = LineScreen()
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
            while let self, !Task.isCancelled, case .stop(let s) = self.screen, s.id == stop.id {
                await self.loadStopLines(stop)
                try? await Task.sleep(for: .seconds(Style.auditSolid ? 600 : 15))  // the accessibility audit: one load, no refresh mid-measure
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
                serviceDown = false; lastUpdated = .now; stopScreen.savedAt = nil
                ArrivalCache.save(stop: stop.id, fresh)
                await loadStopBuses(fresh)
                return
            }
            // keep the timetable estimates already found (they don't change every 15 s)
            let known = Dictionary((stopScreen.lines ?? []).compactMap { l in l.scheduled.map { (l.line, $0) } }, uniquingKeysWith: { a, _ in a })
            let lastLive = Set((stopScreen.lines ?? []).filter(\.lastToday).map(\.line))
            stopScreen.lines = fresh.map { var l = $0; if l.arrivalsMinutes.isEmpty { l.scheduled = known[l.line] } else { l.lastToday = lastLive.contains(l.line) }; return l }
            serviceDown = false; lastUpdated = .now; stopScreen.savedAt = nil
            ArrivalCache.save(stop: stop.id, fresh)
            noteArrivals(fresh)
            Task { [oasa] in await oasa.observe(stop: stop.id, lines: fresh) }  // learn (History)
            async let buses: Void = loadStopBuses(fresh)
            if known.isEmpty { await addSchedules(stop: stop.id) }
            await buses
        } catch {
            failed(error)
            guard case .stop(let s) = screen, s.id == stop.id else { return }
            // offline: what was last seen here, with when (only until live times come back)
            if stopScreen.lines?.isEmpty ?? true || stopScreen.savedAt != nil, let saved = ArrivalCache.load(stop: stop.id) {
                stopScreen.lines = saved.lines; stopScreen.savedAt = saved.at
            }
            if stopScreen.lines == nil { stopScreen.lines = [] }  // don't stay on "Loading…"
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
        var out: [(vehicle: Vehicle, line: String)] = [], unseen: Set<String> = []
        await withTaskGroup(of: ([(vehicle: Vehicle, line: String)], String?).self) { group in
            for l in lines where !l.vehicles.isEmpty {
                group.addTask { [transit] in
                    // nil: the feed couldn't be had (then nothing is said about ghosts)
                    guard let live = (try? await transit.live(line: l.line))?.vehicles else { return ([], nil) }
                    let found = live.filter { l.vehicles.contains($0.id) }.map { ($0, l.line) }
                    // the soonest bus OASA predicts, nowhere on a feed that has the line's other buses
                    let ghost = !live.isEmpty && !live.contains { $0.id == l.vehicles.first } && (l.arrivalsMinutes.first ?? 0) > 2
                    return (found, ghost ? l.line : nil)
                }
            }
            for await (found, ghost) in group { out += found; if let ghost { unseen.insert(ghost) } }
        }
        if case .stop = screen {
            stopScreen.buses = out
            stopScreen.unseen = unseen
            renewRoutes()  // every refresh: the new fixes' roads (old ones pulled buses back to their old road)
        }
    }

    /// Lines with no bus on the road get the timetable's next arrival (fetched side by side).
    func addSchedules(stop: String) async {
        guard let lines = stopScreen.lines else { return }
        let idle = lines.filter { $0.arrivalsMinutes.isEmpty && !$0.lineCode.isEmpty }
        let found = await withTaskGroup(of: (String, Scheduled?).self) { group in
            for l in idle {
                group.addTask { [oasa] in (l.line, await oasa.scheduledArrival(lineCode: l.lineCode, routeTypes: l.routeTypes, stopID: stop)) }
            }
            var out: [String: Scheduled] = [:]
            for await (id, s) in group { if let s { out[id] = s } }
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
                    group.addTask { [oasa] in await oasa.departuresLeft(lineCode: l.lineCode, routeTypes: l.routeTypes, stopID: stop) == 0 ? l.line : nil }
                }
                var out: Set<String> = []
                for await id in group { if let id { out.insert(id) } }
                return out
            }
        }
        guard case .stop(let s) = screen, s.id == stop else { return }
        stopScreen.lines = lines.map { var l = $0; l.scheduled = found[l.line]; l.lastToday = lastLive.contains(l.line); return l }
            .sorted { a, b in
                let ta = a.arrivalsMinutes.first.map { Double($0) * 60 } ?? a.scheduled.map { $0.arrive.timeIntervalSinceNow } ?? .infinity
                let tb = b.arrivalsMinutes.first.map { Double($0) * 60 } ?? b.scheduled.map { $0.arrive.timeIntervalSinceNow } ?? .infinity
                return ta < tb
            }
    }

}
