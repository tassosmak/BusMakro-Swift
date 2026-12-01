import SwiftUI
import BusMakroKit
import CoreLocation
import Foundation
import UserNotifications
#if os(iOS)
import ActivityKit
#endif

/// Bus alerts: "notify me when this bus is N stops from my stop" (oasa/app/watch.py). The watch
/// keeps checking the line every 20 s, posts one notification, then ends; or ends quietly when the
/// bus passes the stop or disappears for 10 minutes. While a watch is set the app keeps location on
/// in the background, so the checks carry on with the app closed or the phone locked.
/// On iPhone a Live Activity shows the countdown on the lock screen and in the Dynamic Island,
/// from when the alert is set until the bus reaches the stop.
struct BusWatch: Hashable, Codable {
    enum Kind: Hashable, Codable {
        /// 🔔 "notify me when this bus is N stops from my stop"
        case alert
        /// ⌖ following it on the map: the Live Activity counts down to your stop, no notification
        case follow
        /// "wake me at my stop": you're on the bus; a buzz before the stop you get off at
        case ride
    }
    let line: String, stop: String, stopName: String, stops: Int
    var kind: Kind = .alert
    var seen = Date()
    /// The notification went out; the watch carries on to the stop for the Live Activity.
    var notified = false
    /// "This is your stop" went out (a ride's second buzz, at the stop itself).
    var atStopSent = false
    /// Stops to go at the last reading: nil until the bus is on a route through the stop.
    var lastAway: Int?
    var started = Date()
    /// "Leave now" went out (once a watch).
    var leaveSent = false
    /// At the last reading: the next stop on the bus's way, and seconds until it reaches yours (riding mode).
    var nextStopName: String?
    var secondsLeft: Double?
    /// An alert you'll board: where you get off. Once the bus has been at your stop, the alert turns into
    /// "wake me" to it (a buzz one stop before and at it), with no need to set it on the bus.
    var dropStop: String?
    /// Where on its route the bus was last heading (a stop index): a loop line's next reading is matched
    /// from there on, not to the other pass along the same street.
    var routeIndex: Int?
    /// Readings in a row that found the bus no longer heading to the stop (one isn't enough to say it passed).
    var gone = 0
    var dropName: String?
    /// An alert by time instead of stops: notify when it's this many minutes from the stop.
    var minutes: Int?
    /// Where the bus was at the last reading (for the Watch's map).
    var busLat: Double?
    var busLon: Double?
    /// The road from the bus to the stop at the last reading (for the Watch's map), [lat, lon] pairs.
    var road: [[Double]]?
    /// A ride: the stops it had to go when it was first seen (the Watch's progress bar).
    var rideTotal: Int?
    /// The bus after this one at the stop (if you miss it, the alert moves to it).
    var backupBus: String?
    /// This alert is the one after a bus you missed.
    var afterMissed = false
}

/// Bus alerts kept on the phone: iOS may close the app in the background (memory, a long wait), and
/// the alert you set was lost with it, silently. Saved on every change; at the next launch the ones
/// set in the last 90 minutes (a bus doesn't take longer) are picked up again, with their Live Activity.
enum SavedWatches {
    static let key = "busWatches"
    /// What's worth keeping changed: which alerts there are, what kind, where to, and what went out.
    static func differ(_ a: [String: BusWatch], _ b: [String: BusWatch]) -> Bool {
        func key(_ w: BusWatch) -> String { "\(w.kind)|\(w.stop)|\(w.stops)|\(w.notified)|\(w.atStopSent)|\(w.leaveSent)|\(w.dropStop ?? "")|\(w.minutes ?? -1)" }
        return a.count != b.count || a.contains { k, w in b[k].map(key) != key(w) }
    }

    static func save(_ w: [String: BusWatch]) {
        // following a bus on the map is just for that look: not kept
        // (the map's road and the bus's position are drawn again from the next reading)
        let kept = w.filter { $0.value.kind != .follow }.mapValues { var x = $0; x.road = nil; x.busLat = nil; x.busLon = nil; return x }
        if kept.isEmpty { UserDefaults.standard.removeObject(forKey: key); return }
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: key) }
    }
    static func load() -> [String: BusWatch] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let w = try? JSONDecoder().decode([String: BusWatch].self, from: d) else { return [:] }
        return w.filter { Date().timeIntervalSince($0.value.started) < 90 * 60 }
    }
}

extension Model {
    /// At launch: the alerts a closed app left, watched again (their Live Activities carry on).
    func restoreWatches() {
        let saved = SavedWatches.load()
        LiveBus.endLeftovers(keep: Set(saved.keys))
        guard !saved.isEmpty else { SavedWatches.save([:]); return }
        watches = saved
        startWatchLoop()
    }

    static let watchChoices = [1, 2, 3, 5]

    /// Following a bus on a line: its Live Activity counts down the stops to the selected stop
    /// (unless an alert or a ride already shows one). Called when `pinned` changes.
    func followChanged(from old: String?, to new: String?) {
        lineScreen.pinMisses = 0  // a new bus starts with a clean count
        if let old, old != new, watches[old]?.kind == .follow { watches[old] = nil; LiveBus.end(old) }
        guard let bus = new, watches[bus] == nil, case .line(let line, _) = screen, let stop = lineScreen.stop else { return }
        watches[bus] = BusWatch(line: line, stop: stop, stopName: Names.place(lineScreen.detail?.stops[stop]?.name ?? stop, ""), stops: 0, kind: .follow, notified: true)
        checkWatches(line: line, vehicles: lineScreen.vehicles)
        startWatchLoop()
    }

    /// "Wake me at my stop": on bus `bus`, a notification one stop before `stop`, and again at it;
    /// the Live Activity counts down to it.
    func ride(_ bus: String, to stop: String) {
        guard case .line(let line, _) = screen else { return }
        let name = Names.place(lineScreen.detail?.stops[stop]?.name ?? stop, "")  // in the app's language (the Live Activity showed Greek)
        LiveBus.end(bus)  // a follow or alert countdown to another stop makes way
        watches[bus] = BusWatch(line: line, stop: stop, stopName: name, stops: 1, kind: .ride)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])  /* time-sensitive comes from the entitlement */ { _, _ in }
        if pinned != bus { pinned = bus }
        checkWatches(line: line, vehicles: lineScreen.vehicles)
        startWatchLoop()
        AccessibilityNotification.Announcement(String(localized: "You'll be woken before \(Names.place(name, ""))")).post()
    }

    /// The bus you're riding with a "wake me" set, if any.
    var riding: (bus: String, watch: BusWatch)? {
        watches.first { $0.value.kind == .ride }.map { ($0.key, $0.value) }
    }

    func watch(_ bus: String, stops n: Int?) {
        guard let n else {
            watches[bus] = nil; LiveBus.end(bus)
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["watch-\(bus)", "ride-\(bus)"])
            AccessibilityNotification.Announcement(String(localized: "Alert off")).post()
            // still following it: its countdown comes back (an alert or a ride had taken its place)
            if pinned == bus { followChanged(from: nil, to: bus) }
            return
        }
        guard case .line(let line, _) = screen, let stop = lineScreen.stop else { return }
        if let old = watches[bus], old.kind != .alert || old.stop != stop { LiveBus.end(bus) }  // the countdown starts afresh for the alert
        watches[bus] = BusWatch(line: line, stop: stop, stopName: Names.place(lineScreen.detail?.stops[stop]?.name ?? stop, ""), stops: n)
        // an earlier alert's notification still in Notification Center would count as this one gone off
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["watch-\(bus)"])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        checkWatches(line: line, vehicles: lineScreen.vehicles)
        startWatchLoop()
        AccessibilityNotification.Announcement(String(localized: "You'll be notified when this bus is \(Speak.stops(n))")).post()
    }

    /// "Notify me when this bus is N minutes from my stop".
    func watch(_ bus: String, minutes m: Int) {
        guard case .line(let line, _) = screen, let stop = lineScreen.stop else { return }
        if let old = watches[bus], old.kind != .alert || old.stop != stop { LiveBus.end(bus) }
        var w = BusWatch(line: line, stop: stop, stopName: Names.place(lineScreen.detail?.stops[stop]?.name ?? stop, ""), stops: 0)
        w.minutes = m
        w.dropStop = watches[bus]?.dropStop; w.dropName = watches[bus]?.dropName
        watches[bus] = w
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["watch-\(bus)"])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        checkWatches(line: line, vehicles: lineScreen.vehicles)
        startWatchLoop()
        AccessibilityNotification.Announcement(String(localized: "You'll be notified \(m) min before this bus gets here")).post()
    }

    /// The stop you'll get off at, for an alert on a bus you're waiting for (nil: none).
    func setDropoff(_ bus: String, stop: String?, name: String?) {
        guard watches[bus]?.kind == .alert else { return }
        watches[bus]?.dropStop = stop; watches[bus]?.dropName = name
        if let name { AccessibilityNotification.Announcement(String(localized: "Tracking it to \(name) once you're on")).post() }
    }

    /// Minutes on foot from you to a stop (streets aren't straight: ×1.3, at your walking pace); nil
    /// without a fix, under 2 minutes (you're there) or over an hour (you're not walking it).
    func walkMinutes(to s: LineDetail.StopInfo?) -> Int? {
        guard let s, let u = userLocation else { return nil }
        let m = Int((Geo.distance(u.latitude, u.longitude, s.lat, s.lon) * 1.3 / TripPlanner.walkPerMinute).rounded())  // your pace (Settings)
        return (2...60).contains(m) ? m : nil
    }

    /// Compare watched buses in a fresh response; notify (once) when one is close enough.
    func checkWatches(line: String, vehicles: [Vehicle], detail: LineDetail? = nil) {
        guard let detail = detail ?? lineScreen.detail else { return }
        for (bus, w) in watches where w.line == line {
            guard let v = vehicles.first(where: { $0.id == bus }) else {
                if Date().timeIntervalSince(w.seen) > 600 { watches[bus] = nil; LiveBus.end(bus) }  // lost
                continue
            }
            watches[bus]?.seen = Date()
            guard let a = LineMath.approaching(w.stop, detail: detail, live: [v], official: w.stop == lineScreen.stop ? lineScreen.official : [:],
                                               from: w.routeIndex).first else {
                // one reading that doesn't fit (a loop's other pass, a GPS jump) isn't "passed": only
                // two in a row, or right after it was at or next to the stop (it dropped the 810 mid-ride)
                if (w.lastAway ?? .max) > 1 && w.gone < 1 { watches[bus]?.gone = w.gone + 1; continue }
                // not on a route through the stop yet: a bus on its way out, to turn round at the end
                // and come back (setting "wake me" on one ended it at once with "This is your stop")
                if w.lastAway == nil {
                    if Date().timeIntervalSince(w.started) > 1800 { watches[bus] = nil; LiveBus.end(bus) }  // never came this way
                    continue
                }
                // passed the stop. OASA's fixes are 20-40 s apart, so a short stop can fall between two
                // readings: a ride that never saw the bus at the stop still gets its buzz, late but sent
                if w.kind == .ride && !w.atStopSent && (w.lastAway ?? .max) <= 3 {
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "ride-\(bus)",
                        content: Self.wake(stopName: w.stopName, now: true), trigger: nil))
                }
                // gone past while you weren't on it (you're more than 150 m from it): missed. The alert moves to
                // the next bus, and the Watch follows it ("Missed it: the next one in 12 min")
                let missed: Bool = {
                    guard w.kind == .alert, let u = userLocation, let la = w.busLat, let lo = w.busLon else { return false }
                    return Geo.distance(u.latitude, u.longitude, la, lo) > 150
                }()
                if missed, let next = w.backupBus, watches[next] == nil {
                    LiveBus.end(bus)
                    watches[bus] = nil
                    var n = BusWatch(line: w.line, stop: w.stop, stopName: w.stopName, stops: w.stops)
                    n.minutes = w.minutes; n.dropStop = w.dropStop; n.dropName = w.dropName; n.afterMissed = true
                    watches[next] = n
                    let c = UNMutableNotificationContent()
                    c.title = String(localized: "Missed the \(w.line)?")
                    c.body = String(localized: "The next one is on its way to \(w.stopName): following that one now.")
                    c.sound = .default
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "missed-\(bus)", content: c, trigger: nil))
                    continue
                }
                // you were waiting for it with a drop-off chosen: now on it, tracked to where you get off
                if w.kind == .alert, !missed, let s = w.dropStop {
                    LiveBus.end(bus)
                    watches[bus] = BusWatch(line: w.line, stop: s, stopName: w.dropName ?? s, stops: 1, kind: .ride)
                    let c = UNMutableNotificationContent()
                    c.title = String(localized: "On the \(w.line)? Tracking it to \(w.dropName ?? s)")
                    c.body = String(localized: "You'll get a buzz one stop before, and at the stop.")
                    c.sound = .default
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "boarded-\(bus)", content: c, trigger: nil))
                    continue
                }
                watches[bus] = nil
                LiveBus.end(bus, arrived: true)
                continue
            }
            // never jumps forward by more than a stop or two in one reading on a ride or alert that was
            // further away: on a loop that's the other pass matching, not the bus (it said "Now" 8 stops early)
            if let last = w.lastAway, last - a.stopsAway > 3, w.gone < 1 { watches[bus]?.gone = w.gone + 1; continue }
            watches[bus]?.gone = 0
            watches[bus]?.lastAway = a.stopsAway
            if let i = a.index { watches[bus]?.routeIndex = i }
            let walk = w.kind == .ride ? nil : walkMinutes(to: detail.stops[w.stop])
            // time to go: the walk takes as long as the bus has left (once, while it's still catchable)
            // (only while it's still catchable: a bus that gets there well before you'd walk it isn't "leave now")
            let leave = walk.map { Double($0) >= a.seconds / 60 - 1 && Double($0) <= a.seconds / 60 + 2 } ?? false
            if leave && !w.leaveSent {
                watches[bus]?.leaveSent = true
                let c = UNMutableNotificationContent()
                c.title = String(localized: "Leave now for the \(line)")
                c.body = String(localized: "It reaches \(w.stopName) in \(max(1, Int(a.seconds / 60))) min; the walk is \(walk ?? 0) min.")
                c.sound = .default
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "leave-\(bus)", content: c, trigger: nil))
            }
            // the next bus after this one, as a backup if you miss it
            let others = LineMath.approaching(w.stop, detail: detail, live: vehicles.filter { $0.id != bus }, official: w.stop == lineScreen.stop ? lineScreen.official : [:])
            let backup = others.filter { $0.seconds > a.seconds + 30 }.min { $0.seconds < $1.seconds }
            let then = backup.map { Int(($0.seconds / 60).rounded()) }
            watches[bus]?.backupBus = backup?.vehicle.id
            if w.kind == .ride, w.rideTotal == nil { watches[bus]?.rideTotal = max(a.stopsAway, 1) }
            // where it is: the next stop ahead of it on its way to yours (the nearest of all the line's
            // stops could be across the road, going the other way, or one it had already passed)
            let ahead = detail.variants.values.filter { $0.stops.contains(w.stop) }.lazy.compactMap { var0 in
                Movement.nextStop(var0.shape, stops: var0.stops.compactMap { id in detail.stops[id].map { (id, $0.lat, $0.lon) } },
                                  target: w.stop, bus: (v.latitude, v.longitude))
            }.first
            let near = (ahead ?? v.nextStopID).flatMap { detail.stops[$0] }
            // the map on the right: the road from the bus to the stop, on the route the bus is driving
            if let s = detail.stops[w.stop] {
                let at = (v.latitude, v.longitude), to = (s.lat, s.lon)
                let road = detail.variants.values.filter { $0.stops.contains(w.stop) }
                    .compactMap { Movement.slice($0.shape, from: at, to: to) }.min { $0.count < $1.count }
                watches[bus]?.road = road
                LiveMap.update(bus: bus, route: road ?? [[v.latitude, v.longitude], [s.lat, s.lon]],
                               stop: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon),
                               at: CLLocationCoordinate2D(latitude: v.latitude, longitude: v.longitude))
            }
            watches[bus]?.nextStopName = a.stopsAway > 0 ? near.map { Names.place($0.name, "") } : nil
            watches[bus]?.secondsLeft = a.seconds
            watches[bus]?.busLat = v.latitude; watches[bus]?.busLon = v.longitude
            LiveBus.update(bus, watch: w, stopsAway: a.stopsAway, seconds: a.seconds, walk: walk, leave: leave,
                           then: then, next: a.stopsAway > 0 ? near.map { Names.place($0.name, "") } : nil)
            if w.kind == .ride {
                // one stop before: "your stop is next"; then at the stop itself: "this is your stop"
                if a.stopsAway == 1 && !w.notified {
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "ride-\(bus)",
                        content: Self.wake(stopName: w.stopName, now: false), trigger: nil))
                    watches[bus]?.notified = true
                }
                if a.stopsAway == 0 && !w.atStopSent {
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "ride-\(bus)",
                        content: Self.wake(stopName: w.stopName, now: true), trigger: nil))
                    watches[bus]?.notified = true; watches[bus]?.atStopSent = true
                }
                continue
            }
            let close = w.minutes.map { a.seconds <= Double($0) * 60 } ?? (a.stopsAway <= w.stops)
            if !close && !w.notified {
                // not yet: also book it for when the bus should get there, so it still comes if iOS
                // has suspended the app by then (each reading moves the booking; same identifier)
                let perStop = a.seconds / Double(max(1, a.stopsAway))
                let due = w.minutes.map { a.seconds - Double($0) * 60 } ?? (a.seconds - perStop * Double(w.stops))
                if due > 5 {
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "watch-\(bus)",
                        content: Self.alert(line: line, bus: bus, stopsAway: w.stops, stopName: w.stopName, minutes: w.minutes),
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: due, repeats: false)))
                }
            }
            if close && !w.notified {
                // the booked one may have gone off already while the app was asleep: then not again
                let id = "watch-\(bus)", stopsAway = a.stopsAway, stopName = w.stopName
                let mins = w.minutes.map { _ in max(1, Int((a.seconds / 60).rounded())) }
                Task { @MainActor in
                    let center = UNUserNotificationCenter.current()
                    guard !(await center.deliveredNotifications()).contains(where: { $0.request.identifier == id }) else { return }
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                    let content = Self.alert(line: line, bus: bus, stopsAway: stopsAway, stopName: stopName, minutes: mins)
                    try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                }
                // keep it to the stop: for the countdown, and for a drop-off chosen (it turns into the ride
                // when the bus has been at your stop; ended here, "track it after you board" never happened)
                if LiveBus.running(bus) || w.dropStop != nil { watches[bus]?.notified = true }
                else { watches[bus] = nil }
            }
        }
        #if os(iOS)
        if Flags.on(.appleWatch) { WatchSync.shared.send() }  // the Watch shows the tracked bus as it moves
        #endif
    }

    static func wake(stopName: String, now: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let name = Names.place(stopName, "")
        content.title = now ? String(localized: "This is your stop") : String(localized: "Your stop is next")
        content.body = now ? String(localized: "Get off at \(name).") : String(localized: "Get ready to get off at \(name).")
        content.sound = .default
        content.interruptionLevel = .timeSensitive  // through Focus: it's the one you mustn't miss
        return content
    }

    static func alert(line: String, bus: String, stopsAway: Int, stopName: String, minutes: Int? = nil) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your \(line) is almost here")
        content.body = minutes.map { String(localized: "Bus \(bus) reaches \(stopName) in \($0) min.") } ?? (stopsAway == 0 ? String(localized: "Bus \(bus) is arriving at \(stopName) now.")
            : stopsAway == 1 ? String(localized: "Bus \(bus) is 1 stop away from \(stopName).")
            : String(localized: "Bus \(bus) is \(stopsAway) stops away from \(stopName)."))
        content.sound = .default
        return content
    }

    /// How long until the alerts look again: 20 s once a bus is within 12 minutes (the "leave now" and
    /// "almost here" moments), 40 s before that, 60 s while the soonest is over 20 minutes away. Every
    /// look wakes the radio, in the background too, and an alert is often set long before its bus comes.
    var watchPollSeconds: Double {
        let soonest = watches.values.compactMap(\.secondsLeft).min()
        guard let soonest else { return 20 }
        return soonest > 20 * 60 ? 60 : soonest > 12 * 60 ? 40 : 20
    }

    func startWatchLoop() {
        guard watchTask == nil else { return }
        keepRunningInBackground(true)
        watchTask = Task { [weak self] in
            // each line's route once (it was read from disk and decoded every 20 s, in the background too)
            var routes: [String: LineDetail] = [:]
            while let self, !self.watches.isEmpty {
                try? await Task.sleep(for: .seconds(self.watchPollSeconds))
                for line in Set(self.watches.values.map(\.line)) {
                    if routes[line] == nil { routes[line] = try? await TransitClient().detail(line: line) }
                    if let live = try? await TransitClient().live(line: line),
                       let detail = routes[line] {
                        self.checkWatches(line: line, vehicles: live.vehicles, detail: detail)
                    }
                }
            }
            self?.watchTask = nil
            // a followed trip still needs it (turned off here, the trip froze with the app suspended)
            if self?.followed == nil { self?.keepRunningInBackground(false) }
        }
    }
}

/// The Live Activities of bus alerts, one per watched bus (iPhone only; no-ops elsewhere).
@MainActor
enum LiveBus {
    #if os(iOS)
    private static var activities: [String: Activity<BusActivityAttributes>] = [:]
    #endif

    /// At launch: the Live Activities a previous run left behind. Those of alerts picked up again
    /// (`keep`: the buses whose alerts were restored) carry on; the rest end (they'd sit on the Lock
    /// Screen with a frozen countdown for up to 8 hours).
    static func endLeftovers(keep: Set<String> = []) {
        #if os(iOS)
        for a in Activity<BusActivityAttributes>.activities where !activities.values.contains(where: { $0.id == a.id }) {
            if keep.contains(a.attributes.bus), activities[a.attributes.bus] == nil { activities[a.attributes.bus] = a; continue }
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }

    static func running(_ bus: String) -> Bool {
        #if os(iOS)
        return activities[bus] != nil
        #else
        return false
        #endif
    }

    /// Start the activity on the first reading, then update it.
    static func update(_ bus: String, watch w: BusWatch, stopsAway: Int, seconds: Double, walk: Int? = nil,
                       leave: Bool = false, then: Int? = nil, next: String? = nil) {
        #if os(iOS)
        var state = BusActivityAttributes.ContentState(stopsAway: stopsAway, arrival: Date().addingTimeInterval(max(0, seconds)))
        state.walkMinutes = w.kind == .ride ? nil : walk
        state.leaveNow = w.kind != .ride && leave
        state.thenMinutes = w.kind == .ride ? nil : then
        state.nextStop = next
        state.mapFile = LiveMap.file(bus)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))  // the minutes go out of date after a minute
        if let a = activities[bus] {
            Task { await a.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            let attrs = BusActivityAttributes(line: w.line, bus: bus, stopID: w.stop, stopName: w.stopName, alertAt: w.stops, riding: w.kind == .ride)
            do { activities[bus] = try Activity.request(attributes: attrs, content: content) }
            catch { print("Live Activity failed: \(error)") }
        }
        #endif
    }

    /// A new map of the road to the stop is ready: the activity shows it (the rest as it was).
    static func setMap(_ bus: String, file: String) {
        #if os(iOS)
        guard let a = activities[bus] else { return }
        var state = a.content.state
        state.mapFile = file
        Task { await a.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))) }
        #endif
    }

    /// End it: "Now" for a moment when the bus got there, else straight away.
    static func end(_ bus: String, arrived: Bool = false) {
        #if os(iOS)
        LiveMap.clear(bus)
        guard let a = activities.removeValue(forKey: bus) else { return }
        var state = a.content.state
        state.arrived = arrived
        Task { await a.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: arrived ? .after(.now + 120) : .immediate) }
        #endif
    }
}
