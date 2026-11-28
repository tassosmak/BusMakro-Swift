import BusMakroKit
import CoreLocation
import Foundation
import SwiftUI
import UserNotifications
#if os(iOS)
import ActivityKit
#endif

/// "Follow this trip": the trip goes step by step on the Lock Screen and in the Dynamic Island as
/// you walk and ride, from where you are. A buzz one stop before each place to get off and again at
/// it (through Focus, like "wake me"). Steps move on by location: reaching the end of a walk, the
/// ride's stops going by. Location stays on in the background while a trip is followed.
struct FollowedTrip {
    let trip: TripPlanner.Trip
    let leaving: Date
    var step = 0
    let started = Date()
    /// Rides whose "next stop" and "this is your stop" buzzes went out (leg indexes).
    var warned: Set<Int> = []
    var arrivedSent: Set<Int> = []
    /// For each ride: the furthest stop seen passed, so a stop is never counted twice.
    var passed: [Int: Int] = [:]
    /// For each bus ride: the bus you're to catch (OASA's vehicle), and whether "missed it?" or the
    /// tight-connection warning went out.
    var expected: [Int: String] = [:]
    var missedSent: Set<Int> = []
    var transferSent: Set<Int> = []

    var leg: TripPlanner.Leg { trip.legs[min(step, trip.legs.count - 1)] }
    var destination: String { Names.place(trip.legs.last?.to.name ?? "", nil) }
    var arrive: Date { leaving.addingTimeInterval(Double(trip.minutes) * 60) }
}

extension Model {
    func startFollowing(_ trip: TripPlanner.Trip, leaving: Date) {
        stopFollowing()
        followed = FollowedTrip(trip: trip, leaving: max(leaving, Date()))
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])  /* time-sensitive comes from the entitlement */ { _, _ in }
        keepRunningInBackground(true)
        TripLive.start(followed!)
        followTask = Task { [weak self] in
            var n = 0
            while let self, self.followed != nil, !Task.isCancelled {
                self.followTick()
                if n % 8 == 0 { await self.checkConnections() }  // about once a minute: missed it? and the next change
                n += 1
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    func stopFollowing(arrived: Bool = false) {
        followTask?.cancel(); followTask = nil
        guard followed != nil else { return }
        followed = nil
        TripLive.end(arrived: arrived)
        if watches.isEmpty { keepRunningInBackground(false) }
    }

    /// Move the trip on from where you are now.
    func followTick() {
        guard var f = followed else { return }
        // a trip that's long over (left in a drawer): end it
        if Date().timeIntervalSince(f.arrive) > 45 * 60 { stopFollowing(); return }
        guard let u = userLocation else { TripLive.update(f, model: self); return }
        func metres(_ p: TripPlanner.Place) -> Double { Geo.distance(u.latitude, u.longitude, p.lat, p.lon) }

        // catching up: with no fix for a while (underground, phone in a bag) the trip can be stuck on
        // an earlier step while you're already riding a later leg. If you're on a later ride's route,
        // past its first stop, jump to it (a real ride home → M3 stayed on "get on the metro").
        // Not while you're still on the current ride's route (two rides can share a road).
        let current = f.leg
        let onCurrent = current.mode != .walk
            && (current.path.isEmpty ? [current.from, current.to] : current.path).contains { metres($0) < 160 }
        for j in (f.step + 1)..<max(f.step + 1, f.trip.legs.count) where !onCurrent && f.trip.legs[j].mode != .walk {
            let l = f.trip.legs[j]
            let path = l.path.isEmpty ? [l.from, l.to] : l.path
            if let (k, d) = path.enumerated().map({ ($0.offset, metres($0.element)) }).min(by: { $0.1 < $1.1 }),
               k >= 1, d < 120 {
                for skipped in f.step..<j { f.warned.insert(skipped); f.arrivedSent.insert(skipped) }  // no late buzzes for rides already over
                f.step = j
                f.passed[j] = max(f.passed[j] ?? 0, k)
            }
        }

        var moved = true
        while moved, f.step < f.trip.legs.count {
            moved = false
            let leg = f.leg, i = f.step
            if leg.mode == .walk {
                // there (or already at the next ride's stop, or on it)
                let next = i + 1 < f.trip.legs.count ? f.trip.legs[i + 1] : nil
                if metres(leg.to) < 45 || (next.map { $0.mode != .walk && metres($0.from) < 45 } ?? false) {
                    if next == nil { followed = f; stopFollowing(arrived: true); notifyArrived(f.destination); return }
                    f.step += 1; moved = true
                }
            } else {
                let path = leg.path.isEmpty ? [leg.from, leg.to] : leg.path
                // the stop you're nearest, if you're on the route at all
                if let (k, d) = path.enumerated().map({ ($0.offset, metres($0.element)) }).min(by: { $0.1 < $1.1 }), d < 160 {
                    let before = f.passed[i] ?? 0
                    f.passed[i] = max(before, k)
                    let left = path.count - 1 - f.passed[i]!
                    // on board: past the first stop, or well away from it (a one-stop ride is "one
                    // stop left" already on the platform: it buzzed "your stop is next" while waiting)
                    let onBoard = f.passed[i]! >= 1 || metres(path[0]) > 200
                    if left == 1, onBoard, !f.warned.contains(i) {
                        f.warned.insert(i)
                        post("trip-next-\(i)", Self.wake(stopName: leg.to.name, now: false))
                    }
                    // at the last stop: a bus stop is a point, a station a big place whose exits
                    // can be well away from its point
                    if left == 0, d < (leg.mode == .bus ? 70 : 160) {
                        if !f.arrivedSent.contains(i) {
                            f.arrivedSent.insert(i)
                            post("trip-at-\(i)", Self.wake(stopName: leg.to.name, now: true))
                        }
                        if i + 1 < f.trip.legs.count { f.step += 1; moved = true }
                        else { followed = f; stopFollowing(arrived: true); return }
                    }
                }
                // off the bus already: you're nearer the walk's end than its start
                if !moved, i + 1 < f.trip.legs.count, f.trip.legs[i + 1].mode == .walk,
                   metres(f.trip.legs[i + 1].to) < 45 {
                    f.step += 2; moved = true
                    if f.step >= f.trip.legs.count { followed = f; stopFollowing(arrived: true); notifyArrived(f.destination); return }
                }
            }
        }
        followed = f
        TripLive.update(f, model: self)
    }

    /// The bus rides around now, against the live arrivals at their stops:
    /// - not yet on board: the bus you were to catch has gone and you're still about → "Missed the 040?"
    ///   with when the next one comes;
    /// - riding, with a change ahead: if the next bus will most likely have left when you get there →
    ///   "Tight change", with the one you'd catch instead. Once each.
    func checkConnections() async {
        guard var f = followed, City.current.isAthens || City.current == .thessaloniki else { return }
        let i = f.step
        // the ride now, or the one after this walk
        let ride = f.trip.legs.indices.first { $0 >= i && f.trip.legs[$0].mode == .bus }
        if let r = ride, !f.missedSent.contains(r), f.passed[r] == nil || f.passed[r] == 0 {
            let leg = f.trip.legs[r]
            if let lines = try? await City.current.stopLines(leg.from.id), let l = lines.first(where: { $0.line == leg.line }) {
                if f.expected[r] == nil { f.expected[r] = l.vehicles.first }
                else if let bus = f.expected[r], !l.vehicles.contains(bus), let u = userLocation,
                        Geo.distance(u.latitude, u.longitude, leg.from.lat, leg.from.lon) < 400 {
                    // it went by while you were still here (or on your way)
                    f.missedSent.insert(r)
                    let c = UNMutableNotificationContent()
                    c.title = String(localized: "Missed the \(leg.line)?")
                    c.body = l.arrivalsMinutes.first.map { String(localized: "The next one is in \(max(1, $0)) min.") }
                        ?? String(localized: "No other one on its way now: plan again from here.")
                    c.sound = .default; c.interruptionLevel = .timeSensitive
                    post("trip-missed-\(r)", c)
                }
            }
        }
        // riding, and a bus change ahead
        if f.trip.legs[i].mode != .walk, let next = f.trip.legs.indices.first(where: { $0 > i && f.trip.legs[$0].mode == .bus }),
           !f.transferSent.contains(next) {
            let now = f.trip.legs[i], path = now.path.isEmpty ? [now.from, now.to] : now.path
            let left = max(0, path.count - 1 - (f.passed[i] ?? 0))
            let rideLeft = Double(now.minutes) * Double(left) / Double(max(1, path.count - 1))
            let walk = f.trip.legs[(i + 1)..<next].reduce(0) { $0 + $1.minutes }
            let eta = rideLeft + Double(walk)  // minutes until you're at the next bus's stop
            let leg = f.trip.legs[next]
            if let lines = try? await City.current.stopLines(leg.from.id), let l = lines.first(where: { $0.line == leg.line }),
               let first = l.arrivalsMinutes.first {
                let after = l.arrivalsMinutes.first { Double($0) >= eta }
                // transfer rescue: another line making the same ride, there after you are
                let rescue: (line: String, minutes: Int)? = {
                    guard Flags.on(.transferRescue), let planner else { return nil }
                    let others = Set(planner.sameRide(from: leg.from.id, to: leg.to.id, except: leg.line))
                    return lines.filter { others.contains($0.line) }
                        .compactMap { o in o.arrivalsMinutes.first(where: { Double($0) >= eta }).map { (o.line, $0) } }
                        .min { $0.1 < $1.1 }
                }()
                // the bus the plan counts on leaves before you can be there, and the next is a long wait
                if Double(first) < eta - 1, (after.map { Double($0) - eta > 6 } ?? true) {
                    f.transferSent.insert(next)
                    let c = UNMutableNotificationContent()
                    c.title = String(localized: "Tight change for the \(leg.line)")
                    c.body = rescue.map { String(localized: "It will likely leave before you get there. Take the \($0.line) instead: it comes about \(max(1, $0.minutes - Int(eta))) min after you arrive and makes the same ride.") }
                        ?? after.map { String(localized: "It will likely leave before you get there; the next is about \(max(1, $0 - Int(eta))) min after you arrive.") }
                        ?? String(localized: "It will likely leave before you get there, and no other one is on its way yet.")
                    c.sound = .default; c.interruptionLevel = .timeSensitive
                    post("trip-transfer-\(next)", c)
                }
            }
        }
        if followed != nil { followed?.expected = f.expected; followed?.missedSent = f.missedSent; followed?.transferSent = f.transferSent }
    }

    private func post(_ id: String, _ content: UNMutableNotificationContent) {
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    private func notifyArrived(_ name: String) {
        let c = UNMutableNotificationContent()
        c.title = String(localized: "You're there")
        c.body = String(localized: "You've reached \(name).")
        c.sound = .default
        post("trip-done", c)
    }

    /// The step in words, for the Live Activity and the trip map.
    static func describe(_ f: FollowedTrip) -> TripStepText {
        let leg = f.leg, i = f.step
        switch leg.mode {
        case .walk:
            let next = i + 1 < f.trip.legs.count ? f.trip.legs[i + 1] : nil
            let to = Names.place(leg.to.name, nil)
            return TripStepText(symbol: "figure.walk",
                                headline: next == nil ? String(localized: "Walk to \(to)") : String(localized: "Walk to the stop: \(to)"),
                                detail: String(localized: "about \(leg.minutes) min"), line: "", color: "", stopsLeft: nil)
        default:
            let path = leg.path.isEmpty ? [leg.from, leg.to] : leg.path
            let color = leg.mode == .bus ? (TripColors.isTrolley(leg.line) ? "#FAB31A" : "#1F6BF2") : (Rail.shared?.line(leg.line)?.color ?? "#7F3FBF")
            let symbol = TripColors.symbol(leg)
            let name = leg.mode == .bus ? leg.line : (Rail.shared?.line(leg.line)?.shown ?? leg.line)
            if let p = f.passed[i], p > 0 {
                let left = max(0, path.count - 1 - p)
                return TripStepText(symbol: symbol, headline: String(localized: "Get off at \(Names.place(leg.to.name, nil))"),
                                    detail: left == 0 ? String(localized: "This stop") : left == 1 ? String(localized: "Next stop") : String(localized: "In \(left) stops"),
                                    line: leg.line, color: color, stopsLeft: left)
            }
            return TripStepText(symbol: symbol, headline: String(localized: "Take the \(name) towards \(Names.place(leg.headsign, nil))"),
                                detail: String(localized: "At \(Names.place(leg.from.name, nil)) · \(Speak.stopCount(leg.stops))"),
                                line: leg.line, color: color, stopsLeft: nil)
        }
    }
}

struct TripStepText {
    let symbol: String, headline: String, detail: String, line: String, color: String
    let stopsLeft: Int?
}

/// The followed trip's Live Activity (iPhone only; no-ops elsewhere).
@MainActor
enum TripLive {
    #if os(iOS)
    private static var activity: Activity<TripActivityAttributes>?
    #endif

    #if DEBUG
    /// A made-up trip on the Lock Screen (Debug): riding the 040, 3 stops to go, then a walk.
    static func test() {
        let attrs = TripActivityAttributes(destination: "Fix", steps: 3, arrive: Date().addingTimeInterval(14 * 60))
        var st = TripActivityAttributes.ContentState(step: 1, symbol: "bus.fill", headline: "Get off at Fix", detail: "From Syntagma · then 4 min on foot")
        st.line = "040"; st.stopsLeft = 3
        activity = try? Activity.request(attributes: attrs, content: ActivityContent(state: st, staleDate: nil))
    }
    #endif

    static func start(_ f: FollowedTrip) {
        #if os(iOS)
        for a in Activity<TripActivityAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attrs = TripActivityAttributes(destination: f.destination, steps: f.trip.legs.count, arrive: f.arrive)
        do { activity = try Activity.request(attributes: attrs, content: ActivityContent(state: state(f), staleDate: nil)) }
        catch { print("Trip Live Activity failed: \(error)") }
        #endif
    }

    static func update(_ f: FollowedTrip, model: Model) {
        #if os(iOS)
        guard let activity else { return }
        let s = state(f)
        guard s != activity.content.state else { return }
        Task { await activity.update(ActivityContent(state: s, staleDate: nil)) }
        #endif
    }

    static func end(arrived: Bool) {
        #if os(iOS)
        guard let a = activity else { return }
        activity = nil
        var s = a.content.state
        s.done = arrived
        if arrived { s.headline = String(localized: "You're there"); s.detail = a.attributes.destination; s.symbol = "flag.checkered" }
        Task { await a.end(ActivityContent(state: s, staleDate: nil), dismissalPolicy: arrived ? .after(.now + 120) : .immediate) }
        #endif
    }

    /// At launch: a trip followed by an earlier run (the app was closed) can't be moved on any more.
    static func endLeftovers() {
        #if os(iOS)
        for a in Activity<TripActivityAttributes>.activities where a.id != activity?.id {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }

    #if os(iOS)
    private static func state(_ f: FollowedTrip) -> TripActivityAttributes.ContentState {
        let t = Model.describe(f)
        return .init(step: f.step, symbol: t.symbol, headline: t.headline, detail: t.detail, line: t.line, color: t.color, stopsLeft: t.stopsLeft)
    }
    #endif
}
