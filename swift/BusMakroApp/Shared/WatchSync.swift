#if os(iOS)
import BusMakroKit
import CoreLocation
import Foundation
import UserNotifications
import WatchConnectivity

/// BusMakro on your iPhone and on your Apple Watch, kept in step over WatchConnectivity.
///
/// To the Watch, as the "application context" (only the latest copy is kept, and the Watch gets it the
/// next time it can, even if it was asleep), whenever any of it changes:
/// - favourite stops, their nicknames and favourite lines; recent stops;
/// - Home, Work and saved trips; the app's language;
/// - the bus alerts set here and the trip being followed (its current step);
/// - the arrivals last seen at stops, for the Watch's no-connection fallback.
///
/// From the Watch, as messages (iOS wakes the app in the background for them):
/// - star or unstar a stop or a line; set or cancel a bus alert;
/// - a stop's arrivals (the iPhone fetches them, which saves the Watch's battery);
/// - a trip to Home, Work or a saved trip, planned from where the Watch is.
@MainActor
final class WatchSync: NSObject, WCSessionDelegate {
    static let shared = WatchSync()
    private var lastSent: NSDictionary?
    /// The app's state (alerts, the followed trip), set when the main view appears.
    weak var model: Model?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.send() }
        }
        // alerts and the followed trip live in memory: looked at again every 10 s (sent only when changed)
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                self?.send()
            }
        }
    }

    // MARK: To the Watch

    private var payload: [String: Any] {
        let d = UserDefaults.standard
        var p: [String: Any] = [
            "city": City.current.rawValue,  // the Watch follows the city chosen here
            "favorites": d.array(forKey: City.current.key("favorites")) ?? [],
            "nicknames": d.dictionary(forKey: "nicknames") ?? [:],
            "favoriteLines": d.stringArray(forKey: City.current.key("favoriteLines")) ?? [],
            "recents": Array((d.array(forKey: City.current.key("recents")) ?? []).prefix(5)),
            "language": Bundle.main.preferredLocalizations.first ?? "en",
            "places": SavedPlace.allCases.reduce(into: [String: Any]()) { out, k in
                if let p = Model.loadPlace(k) { out[k.rawValue] = ["name": p.name, "lat": p.lat, "lon": p.lon] }
            },
            "trips": SavedTrips.load().prefix(5).map { ["id": $0.id, "title": $0.to.name] },
            "arrivals": ArrivalCache.export(maxAge: 3600),
        ]
        if let m = model {
            p["alerts"] = m.watches.filter { $0.value.kind != .follow }.map { bus, w in
                ["bus": bus, "line": w.line, "stop": w.stop, "stopName": w.stopName, "ride": w.kind == .ride]
            }
            if let f = m.followed {
                let t = Model.describe(f)
                p["trip"] = ["symbol": t.symbol, "headline": t.headline, "detail": t.detail, "line": t.line,
                             "destination": f.destination, "arrive": f.arrive.timeIntervalSince1970]
            }
        }
        return p
    }

    func send() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        let p = payload as NSDictionary
        guard p != lastSent else { return }  // UserDefaults changes for many reasons: send only when ours did
        do { try s.updateApplicationContext(payload); lastSent = p } catch { print("Watch sync failed: \(error)") }
        // the Watch app open now: straight to it as well (the context arrives when watchOS chooses)
        if s.isReachable { s.sendMessage(payload, replyHandler: nil, errorHandler: nil) }
    }

    /// "Open on Watch": the stop opens in BusMakro on the Watch (now if it's open, else at its next launch).
    func open(onWatch stop: Stop) {
        let s = WCSession.default
        guard s.activationState == .activated, s.isWatchAppInstalled else { return }
        let m: [String: Any] = ["op": "open", "stop": ["id": stop.id, "name": stop.name, "name_en": stop.nameEnglish,
                                                       "street": stop.street, "lat": stop.latitude, "lon": stop.longitude]]
        if s.isReachable { s.sendMessage(m, replyHandler: nil) { _ in s.transferUserInfo(m) } } else { s.transferUserInfo(m) }
    }

    /// Can a stop be sent to the Watch (one paired, with BusMakro on it)?
    var watchReady: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated && WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
    }

    /// Debug: everything again, every way there is, even unchanged: straight over when the Watch app is
    /// open, as the application context (stamped, so it counts as new), and queued as a transfer.
    /// Returns what happened, for the debug screen.
    func forceSync() -> String {
        guard WCSession.isSupported() else { return "WatchConnectivity isn't supported here" }
        let s = WCSession.default
        guard s.activationState == .activated else { s.activate(); return "Session wasn't active: activating, try again" }
        guard s.isPaired else { return "No Apple Watch paired" }
        guard s.isWatchAppInstalled else { return "BusMakro isn't installed on the Watch" }
        var p = payload; p["sentAt"] = Date().timeIntervalSince1970
        var done: [String] = []
        do { try s.updateApplicationContext(p); lastSent = payload as NSDictionary; done.append("context") } catch { done.append("context failed: \(error.localizedDescription)") }
        s.transferUserInfo(p); done.append("transfer queued")
        if s.isReachable { s.sendMessage(p, replyHandler: nil, errorHandler: { print("Watch message failed: \($0)") }); done.append("message sent") }
        let favs = (payload["favorites"] as? [Any])?.count ?? 0
        return "\(favs) favourites: " + done.joined(separator: ", ")
    }

    /// For the debug screen: paired, installed, reachable.
    var status: String {
        guard WCSession.isSupported() else { return "Not supported" }
        let s = WCSession.default
        guard s.activationState == .activated else { return "Not active" }
        return [s.isPaired ? "paired" : "not paired", s.isWatchAppInstalled ? "app installed" : "app not installed",
                s.isReachable ? "reachable" : "not reachable"].joined(separator: " · ")
    }

    // MARK: From the Watch

    // WatchConnectivity calls these on its own queue: each hops to the main actor (the class is @MainActor;
    // answering there straight from the delegate crashed the app, woken in the background, so the Watch
    // never got its reply: "Your iPhone plans the trip…")
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let m = message
        Task { @MainActor in replyHandler(await self.handle(m)) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let m = message
        Task { @MainActor in _ = await self.handle(m) }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let m = userInfo
        Task { @MainActor in _ = await self.handle(m) }
    }

    private func handle(_ m: [String: Any]) async -> [String: Any] {
        switch m["op"] as? String {
        case "favStop":
            guard let d = m["stop"] as? [String: Any], let s = Self.stop(d), let on = m["on"] as? Bool, let model else { break }
            if model.isFavourite(s) != on { model.toggleFavourite(s) }
        case "favLine":
            guard let line = m["line"] as? String, let on = m["on"] as? Bool, let model else { break }
            if model.isFavouriteLine(line) != on { model.toggleFavouriteLine(line) }
        case "alert":
            guard let bus = m["bus"] as? String, let line = m["line"] as? String, let stop = m["stop"] as? String, let model else { break }
            if m["on"] as? Bool == false { model.watch(bus, stops: nil) }
            else { model.remoteAlert(bus: bus, line: line, stop: stop, stopName: m["stopName"] as? String ?? stop) }
        case "fetch":
            // the iPhone fetches a stop's arrivals for the Watch (and the timetable's next bus for idle lines)
            guard let stop = m["stop"] as? String, let lines = try? await City.current.stopLines(stop) else { return ["ok": false] }
            ArrivalCache.save(stop: stop, lines)
            var out: [[String: Any]] = []
            for l in lines {
                var e: [String: Any] = ["line": l.line, "name": l.name, "name_en": l.nameEnglish, "code": l.lineCode,
                                        "routes": l.routeCodes, "minutes": l.arrivalsMinutes, "vehicles": l.vehicles]
                if City.current.isAthens, l.arrivalsMinutes.isEmpty, !l.lineCode.isEmpty,
                   let s = await OASAClient().scheduledArrival(lineCode: l.lineCode, routeTypes: l.routeTypes, stopID: stop) {
                    e["scheduled"] = s.arrive.timeIntervalSince1970
                }
                out.append(e)
            }
            return ["ok": true, "lines": out]
        case "plan":
            return ["text": await plan(m)]
        case "hello":
            return payload  // the Watch just opened: everything now, not when iOS gets round to the context
        default: break
        }
        send()
        return ["ok": true]
    }

    /// "Take me home" from the Watch: the best trip from where the Watch is, in a sentence.
    private func plan(_ m: [String: Any]) async -> String {
        guard let lat = m["lat"] as? Double, let lon = m["lon"] as? Double else { return String(localized: "BusMakro doesn't know where you are.") }
        let to: TripPlanner.Place?, name: String
        if let k = (m["place"] as? String).flatMap(SavedPlace.init(rawValue:)) { to = Model.loadPlace(k); name = k.title }
        else if let id = m["trip"] as? String, let t = SavedTrips.load().first(where: { $0.id == id }) { to = t.to.place; name = t.to.name }
        else { to = nil; name = "" }
        guard let to else { return String(localized: "Set it in BusMakro on your iPhone first.") }
        guard let index = StopIndex.cached() else { return String(localized: "Open BusMakro on your iPhone once first, so it can learn the stops.") }
        let planner = TripPlanner(index: index, rail: Rail.shared)
        let from = TripPlanner.Place(name: String(localized: "My Location"), lat: lat, lon: lon)
        let rough = await Task.detached { planner.plan(from: from, to: to, limit: 3) }.value  // off the main thread
        let trips = await Model.refine(rough)
        guard let best = trips.first else { return String(localized: "No trip found to \(name).") }
        let arrive = Date().addingTimeInterval(Double(best.minutes) * 60).formatted(date: .omitted, time: .shortened)
        guard let i = best.legs.firstIndex(where: { $0.mode != .walk }) else { return String(localized: "Walk: about \(best.minutes) min, there by \(arrive).") }
        let ride = best.legs[i]
        let when = ride.wait <= 1 ? String(localized: "Leave now") : String(localized: "Leave in \(ride.wait) min")
        return String(localized: "\(when) for the \(best.rides.map(\.line).joined(separator: ", ")) at \(Names.place(ride.from.name, nil)). You'd be at \(name) by \(arrive).")
    }

    private static func stop(_ d: [String: Any]) -> Stop? {
        guard let id = d["id"] as? String, let lat = d["lat"] as? Double, let lon = d["lon"] as? Double else { return nil }
        return Stop(id: id, name: d["name"] as? String ?? "", nameEnglish: d["name_en"] as? String ?? "",
                    street: d["street"] as? String ?? "", latitude: lat, longitude: lon)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.send() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }  // a new Watch paired: talk to it
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in self.lastSent = nil; self.send() } }
    // the Watch app opened: what changed since, straight over
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { Task { @MainActor in if session.isReachable { self.lastSent = nil; self.send() } } }
}

extension Model {
    /// A bus alert set on the Watch: the bus `bus` of `line`, two stops before `stop` (its notification
    /// reaches the Watch too). The alert loop follows the line by itself, whatever is on screen.
    func remoteAlert(bus: String, line: String, stop: String, stopName: String) {
        watches[bus] = BusWatch(line: line, stop: stop, stopName: stopName, stops: 2)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        startWatchLoop()
    }
}
#endif
