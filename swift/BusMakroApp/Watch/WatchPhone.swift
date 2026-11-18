import BusMakroKit
import CoreLocation
import Foundation
import WatchConnectivity

/// The trip followed on the iPhone: its current step, in the iPhone's words.
struct PhoneTrip: Equatable {
    let symbol: String, headline: String, detail: String, line: String, destination: String
    let arrive: Date
}

/// BusMakro on the Watch talking to BusMakro on the iPhone (see the iPhone's WatchSync.swift).
extension WatchModel {
    /// Recents, places, saved trips, alerts and the followed trip, from what the iPhone sent last.
    func readPhoneExtras() {
        guard let p = phone else { return }
        recents = (p["recents"] as? [[String: Any]] ?? []).compactMap(Self.stop).filter { r in !favourites.contains { $0.id == r.id } }
        places = (p["places"] as? [String: [String: Any]] ?? [:]).compactMapValues { d in
            guard let lat = d["lat"] as? Double, let lon = d["lon"] as? Double else { return nil }
            return (d["name"] as? String ?? "", lat, lon)
        }
        savedTrips = (p["trips"] as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? String, let t = d["title"] as? String else { return nil }
            return (id, t)
        }
        phoneAlerts = (p["alerts"] as? [[String: Any]] ?? []).reduce(into: [:]) { out, d in
            if let bus = d["bus"] as? String, let line = d["line"] as? String, let stop = d["stop"] as? String { out["\(stop)|\(line)"] = bus }
        }
        if let t = p["trip"] as? [String: Any], let h = t["headline"] as? String {
            trip = PhoneTrip(symbol: t["symbol"] as? String ?? "arrow.triangle.turn.up.right.circle", headline: h,
                             detail: t["detail"] as? String ?? "", line: t["line"] as? String ?? "",
                             destination: t["destination"] as? String ?? "",
                             arrive: Date(timeIntervalSince1970: t["arrive"] as? Double ?? 0))
        } else { trip = nil }
    }

    /// To the iPhone: now if it's reachable, else queued for when it is.
    func tellPhone(_ m: [String: Any]) {
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        // a message wakes BusMakro on the iPhone in the background (a queued transfer waits for it to open):
        // tried first whatever isReachable says, the queue only if it fails
        s.sendMessage(m, replyHandler: nil) { _ in s.transferUserInfo(m) }
    }

    /// At launch: everything from the iPhone now (the application context can take minutes to arrive).
    func helloPhone() async {
        if let r = await askPhone(["op": "hello"], timeout: 10), r["favorites"] != nil { take(r) }
    }

    /// Ask the iPhone and wait for its answer (nil if it doesn't answer within `timeout` seconds).
    nonisolated func askPhone(_ m: [String: Any], timeout: Double = 8) async -> [String: Any]? {
        guard WCSession.default.activationState == .activated else { return nil }  // not isReachable: the message itself wakes the iPhone app
        return await withCheckedContinuation { (c: CheckedContinuation<[String: Any]?, Never>) in
            let once = Once(c)
            WCSession.default.sendMessage(m, replyHandler: { once.resume($0) }, errorHandler: { _ in once.resume(nil) })
            Task { try? await Task.sleep(for: .seconds(timeout)); once.resume(nil) }
        }
    }

    // MARK: Favourites both ways

    func isFavourite(_ s: Stop) -> Bool { favourites.contains { $0.id == s.id } }

    /// Star or unstar a stop on the Watch: here at once, and on the iPhone (which sends it back to every device).
    func toggleFavourite(_ s: Stop) {
        let on = !isFavourite(s)
        if on { favourites.append(s) } else { favourites.removeAll { $0.id == s.id } }
        tellPhone(["op": "favStop", "on": on, "stop": ["id": s.id, "name": s.name, "name_en": s.nameEnglish,
                                                         "street": s.street, "lat": s.latitude, "lon": s.longitude]])
        updateComplication()
    }

    func toggleFavouriteLine(_ line: String) {
        let on = !favouriteLines.contains(line)
        if on { favouriteLines.insert(line) } else { favouriteLines.remove(line) }
        tellPhone(["op": "favLine", "on": on, "line": line])
    }

    // MARK: Arrivals: through the iPhone when it's near, else straight from OASA

    /// A stop's lines, soonest first: the iPhone fetches them when it's reachable (the Watch's radio
    /// stays off; idle lines get the timetable's next bus too); otherwise the Watch asks OASA itself.
    nonisolated func fetch(_ stop: Stop) async throws -> [StopLine] {
        if WCSession.default.isReachable, let r = await askPhone(["op": "fetch", "stop": stop.id], timeout: 4), r["ok"] as? Bool == true,
           let raw = r["lines"] as? [[String: Any]] {
            let lines = raw.compactMap { d -> StopLine? in
                guard let line = d["line"] as? String else { return nil }
                var l = StopLine(line: line, name: d["name"] as? String ?? "", nameEnglish: d["name_en"] as? String ?? "",
                                 lineCode: d["code"] as? String ?? "", routeCodes: d["routes"] as? [String] ?? [],
                                 arrivalsMinutes: d["minutes"] as? [Int] ?? [], vehicles: d["vehicles"] as? [String] ?? [])
                if let t = d["scheduled"] as? Double { let at = Date(timeIntervalSince1970: t); l.scheduled = Scheduled(depart: at, arrive: at) }
                return l
            }
            return lines.sorted { ($0.arrivalsMinutes.first ?? .max) < ($1.arrivalsMinutes.first ?? .max) }
        }
        return try await lines(at: stop)
    }

    /// The last arrivals seen at a stop, by the Watch or the iPhone, whichever is newer (no connection).
    func saved(_ stopID: String) -> ([StopLine], Date)? {
        let mine = SavedArrivals.load(stopID: stopID)
        var theirs: ([StopLine], Date)?
        if let e = (phone?["arrivals"] as? [String: [String: Any]])?[stopID], let t = e["at"] as? Double {
            let at = Date(timeIntervalSince1970: t), gone = Int(Date.now.timeIntervalSince(at) / 60)
            if gone < 60 {
                let lines = (e["lines"] as? [[String: Any]] ?? []).compactMap { d -> StopLine? in
                    guard let line = d["line"] as? String else { return nil }
                    return StopLine(line: line, name: d["name"] as? String ?? "", nameEnglish: d["name_en"] as? String ?? "", lineCode: "",
                                    routeCodes: [], arrivalsMinutes: (d["minutes"] as? [Int] ?? []).filter { $0 > gone }, vehicles: [])
                }
                theirs = (lines.sorted { ($0.arrivalsMinutes.first ?? .max) < ($1.arrivalsMinutes.first ?? .max) }, at)
            }
        }
        switch (mine, theirs) {
        case let (m?, t?): return m.1 >= t.1 ? m : t
        default: return mine ?? theirs
        }
    }

    // MARK: Take me home

    /// "Home", "Work" or a saved trip's id: the iPhone plans it from where the Watch is, in a sentence.
    func plan(place: String? = nil, trip: String? = nil) async -> String {
        guard let u = location else { return String(localized: "Finding where you are…") }
        var m: [String: Any] = ["op": "plan", "lat": u.latitude, "lon": u.longitude]
        if let place { m["place"] = place }
        if let trip { m["trip"] = trip }
        guard let r = await askPhone(m, timeout: 30), let t = r["text"] as? String else {
            return String(localized: "Your iPhone plans the trip: keep it nearby, with BusMakro installed.")
        }
        return t
    }
}

/// A continuation resumed only once (the reply and the timeout race).
private final class Once: @unchecked Sendable {
    private var c: CheckedContinuation<[String: Any]?, Never>?
    private let lock = NSLock()
    init(_ c: CheckedContinuation<[String: Any]?, Never>) { self.c = c }
    func resume(_ v: [String: Any]?) {
        lock.lock(); let k = c; c = nil; lock.unlock()
        k?.resume(returning: v)
    }
}
