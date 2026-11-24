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
/// - favourite stops, their nicknames and favourite lines; your usual stop now; the app's language;
/// - the buses you're tracking here, live (minutes, stops away, where the bus is), and the trip being
///   followed (its current step): the Watch is the iPhone's companion, it shows what the iPhone is doing;
/// - the arrivals last seen at stops, for the Watch's no-connection fallback.
///
/// From the Watch, as messages (iOS wakes the app in the background for them):
/// - star or unstar a stop or a line; set or cancel a bus alert;
/// - a stop's arrivals (the iPhone fetches them, which saves the Watch's battery);
/// - "I'm on it": an alert turned into the ride to where you get off.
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
            "language": Bundle.main.preferredLocalizations.first ?? "en",
            "arrivals": ArrivalCache.export(maxAge: 3600),
        ]
        if let m = model {
            // what you're tracking: the Watch's home shows it, live (sent again at each reading)
            p["alerts"] = m.watches.filter { $0.value.kind != .follow }.map { bus, w -> [String: Any] in
                var a: [String: Any] = ["bus": bus, "line": w.line, "stop": w.stop, "stopName": w.stopName, "ride": w.kind == .ride,
                                        "notified": w.notified]
                if let n = w.lastAway { a["away"] = n }
                if let s = w.secondsLeft { a["arrive"] = Date().addingTimeInterval(s).timeIntervalSince1970 }
                if let n = w.nextStopName { a["next"] = n }
                if let d = w.dropName { a["drop"] = d }
                if let t = w.rideTotal { a["total"] = t }
                if w.afterMissed { a["afterMissed"] = true }
                if let la = w.busLat, let lo = w.busLon { a["busLat"] = la; a["busLon"] = lo }
                if let s = m.stopIndex?.stops[w.stop] { a["stopLat"] = s.lat; a["stopLon"] = s.lon }
                // the road to your stop, thinned to at most 60 points (the message stays small)
                if let r = w.road, r.count > 1 {
                    let step = max(1, r.count / 60)
                    let thin = stride(from: 0, to: r.count, by: step).map { r[$0] } + [r[r.count - 1]]
                    a["road"] = thin.flatMap { $0.prefix(2) }
                }
                return a
            }
            // the bus you seem to be on (iPhone's location moving with it): the Watch offers to wake you
            if let o = m.onBoard, m.riding == nil { p["onBoard"] = ["line": o.line, "bus": o.bus] }
            // nothing tracked: your usual stop for this time of day comes first on the Watch
            if let c = Commutes.now() {
                p["usual"] = ["id": c.stop.id, "name": c.stop.name, "name_en": c.stop.nameEnglish, "street": c.stop.street,
                              "lat": c.stop.latitude, "lon": c.stop.longitude]
            }
            if let f = m.followed {
                let t = Model.describe(f)
                p["trip"] = ["symbol": t.symbol, "headline": t.headline, "detail": t.detail, "line": t.line,
                             "destination": f.destination, "arrive": f.arrive.timeIntervalSince1970,
                             // which moment it is, for the Watch's wrist taps: walk, board, ride, get off
                             "step": f.step, "steps": f.trip.legs.count, "color": t.color,
                             "kind": f.leg.mode == .walk ? "walk" : (t.stopsLeft == nil ? "board" : (t.stopsLeft! <= 1 ? "getoff" : "ride")),
                             "stopsLeft": t.stopsLeft ?? -1,
                             // where this step goes (the stop to walk to, or where to get off) and the ride's road
                             "toLat": f.leg.to.lat, "toLon": f.leg.to.lon, "toName": Names.place(f.leg.to.name, nil),
                             "path": Array(f.leg.path.prefix(80).flatMap { [$0.lat, $0.lon] })]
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
        case "nearBuses":
            // "On a bus?" from the Watch: the buses nearest the iPhone, nearest first
            guard let model else { return ["buses": []] }
            let b = await model.nearestBuses()
            return ["buses": b.map { ["line": $0.line, "bus": $0.bus, "to": $0.to ?? "", "metres": $0.metres] }]
        case "rideStops":
            // where you could get off: the stops ahead of that bus, from where it is now
            guard let line = m["line"] as? String, let bus = m["bus"] as? String, let model,
                  let d = try? await TransitClient().detail(line: line),
                  let v = try? await TransitClient().live(line: line).vehicles.first(where: { $0.id == bus }) else { return ["stops": []] }
            return ["stops": model.stopsAhead(ofBus: v, detail: d).prefix(30).map { ["id": $0.id, "name": $0.name] }]
        case "ride":
            // wake me at my stop, set on the Watch: the iPhone follows the bus there
            guard let line = m["line"] as? String, let bus = m["bus"] as? String, let stop = m["stop"] as? String, let model else { break }
            LiveBus.end(bus)
            model.watches[bus] = BusWatch(line: line, stop: stop, stopName: m["stopName"] as? String ?? stop, stops: 1, kind: .ride)
            model.onBoard = nil
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            model.startWatchLoop()
        case "board":
            // "I'm on it" from the Watch: the alert becomes the ride to where you get off
            guard let bus = m["bus"] as? String, let model, let w = model.watches[bus], let s = w.dropStop else { break }
            LiveBus.end(bus)
            model.watches[bus] = BusWatch(line: w.line, stop: s, stopName: w.dropName ?? s, stops: 1, kind: .ride)
            model.startWatchLoop()
        case "hello":
            return payload  // the Watch just opened: everything now, not when iOS gets round to the context
        default: break
        }
        send()
        return ["ok": true]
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
