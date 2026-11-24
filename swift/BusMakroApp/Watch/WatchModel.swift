import BusMakroKit
import CoreLocation
import Foundation
import Observation
import UserNotifications
import WatchConnectivity
import SwiftUI
import WidgetKit

/// The Watch app's state: where you are, the stops near you, and your favourite stops.
///
/// Favourites come from the iPhone through iCloud key-value storage: the iPhone app's CloudSync keeps
/// them there under the same keys it uses in UserDefaults ("favorites", "nicknames"), and the Watch
/// reads the same store (its entitlement names the iPhone app's store, not its own). No WatchConnectivity
/// session to keep alive, and it works with the iPhone far away.
@MainActor @Observable
final class WatchModel: NSObject, CLLocationManagerDelegate, WCSessionDelegate {
    var location: CLLocationCoordinate2D?
    var nearby: [Stop] = []
    var favourites: [Stop] = []
    var nicknames: [String: String] = [:]
    /// The location or the nearby stops couldn't be had (no permission, no network).
    var problem: String?
    var loadingNearby = false
    /// Each listed stop's lines (soonest first), fetched with the list: its next bus shows in the row,
    /// and stops no line serves any more (OASA still lists some) drop out.
    var linesAt: [String: [StopLine]] = [:]
    /// When each stop's arrivals were fetched, so the minutes count down between refreshes.
    var fetchedAt: [String: Date] = [:]

    // from the iPhone (WatchPhone.swift)
    /// The buses you're tracking on the iPhone, live (WatchNow.swift).
    var tracked: [PhoneTracked] = []
    /// Your usual stop at this time of day (learned on the iPhone).
    var usual: Stop?
    /// Minutes on foot to the tracked bus's stop, when you aren't there yet (the home's walk).
    var walkMinutes: Int?
    /// Which way you face (compass), while a trip is followed.
    var heading: Double?
    /// The bus the iPhone thinks you're on (moving with it): the home offers "Wake me".
    var onBoard: (line: String, bus: String)?
    /// The bus alerts set on the iPhone: "stopID|line" → the bus.
    var phoneAlerts: [String: String] = [:]
    /// The trip followed on the iPhone, its current step.
    var trip: PhoneTrip?
    /// A stop the iPhone sent ("Open on Apple Watch"), to open now.
    var pendingOpen: Stop?

    private let manager = CLLocationManager()
    private let cloud = NSUbiquitousKeyValueStore.default
    private let oasa = OASAClient()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters  // stops are ~200 m apart: no need for GPS-grade fixes
        if WCSession.isSupported() { WCSession.default.delegate = self; WCSession.default.activate() }
        readFavourites()
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: cloud, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readFavourites() }
        }
        cloud.synchronize()
    }

    // MARK: Favourites (from the iPhone, through iCloud)

    /// What the iPhone last sent over WatchConnectivity (kept, so it's there at the next launch too).
    private static let phoneKey = "phoneFavourites"
    /// Your favourite lines (from the iPhone): first at a stop, with a ★, as on the iPhone.
    var favouriteLines: Set<String> = []

    /// A stop's lines with your favourite ones first (each group soonest first, as it came).
    func ordered(_ lines: [StopLine]) -> [StopLine] {
        lines.filter { favouriteLines.contains($0.line) } + lines.filter { !favouriteLines.contains($0.line) }
    }

    /// Favourites from the iPhone: what it sent straight over (WatchConnectivity) when there is any,
    /// else its iCloud copy.
    func readFavourites() {
        let phone = UserDefaults.standard.dictionary(forKey: Self.phoneKey)
        followPhoneCity()
        let raw = phone?["favorites"] as? [[String: Any]] ?? cloud.array(forKey: City.current.key("favorites")) as? [[String: Any]] ?? []
        favourites = raw.compactMap { d in
            guard let id = d["id"] as? String, let lat = d["lat"] as? Double, let lon = d["lon"] as? Double else { return nil }
            return Stop(id: id, name: d["name"] as? String ?? "", nameEnglish: d["name_en"] as? String ?? "",
                        street: d["street"] as? String ?? "", latitude: lat, longitude: lon)
        }
        nicknames = phone?["nicknames"] as? [String: String] ?? cloud.dictionary(forKey: "nicknames") as? [String: String] ?? [:]
        favouriteLines = Set(phone?["favoriteLines"] as? [String] ?? cloud.array(forKey: City.current.key("favoriteLines")) as? [String] ?? [])
        readPhoneExtras()
        updateComplication()
        Task { await loadLines(favourites) }  // their next buses, without waiting for a location
    }

    /// The home's stops: your usual one now, then your favourites; the nearest ones only when you have none.
    var homeStops: [Stop] {
        let mine = ([hereStop, usual].compactMap { $0 } + favourites).reduce(into: [Stop]()) { out, s in if !out.contains(where: { $0.id == s.id }) { out.append(s) } }
        return mine.isEmpty ? Array(nearby.prefix(3)) : mine
    }

    /// The complications follow your first favourite stop, or the nearest when you have none.
    func updateComplication() {
        // the favourite you're at (the Smart Stack's pick, through the day), else your first one,
        // else the nearest stop
        let atFavourite = favourites.compactMap { s in distance(to: s).map { (s, $0) } }
            .filter { $0.1 < 600 }.min { $0.1 < $1.1 }?.0
        let stop = hereStop ?? atFavourite ?? favourites.first ?? nearby.first
        let near = stop.flatMap { distance(to: $0) }.map { $0 < 600 }
        if ComplicationStop.save(stop.map { ComplicationStop(id: $0.id, title: title($0), near: near, city: City.current.rawValue) }) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// Your nickname for a stop ("Home"), else its name in the Watch's language.
    func title(_ s: Stop) -> String {
        if let n = nicknames["stop:\(s.id)"], !n.isEmpty { return n }
        return WatchNames.place(s.name, s.nameEnglish)
    }

    // MARK: From the iPhone (WatchConnectivity)

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let context = session.receivedApplicationContext  // what came while the app wasn't running
        Task { @MainActor in
            if !context.isEmpty { self.take(context) }
            await self.helloPhone()  // then the latest, straight from the iPhone
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        Task { @MainActor in self.take(context) }
    }

    // the iPhone's force sync: the same payload as a message (app open) or a queued transfer
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in self.take(message) }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in self.take(userInfo) }
    }

    func take(_ context: [String: Any]) {
        if context["op"] as? String == "open" {  // "Open on Apple Watch": not a new state, a stop to show
            if let d = context["stop"] as? [String: Any] { pendingOpen = Self.stop(d) }
            return
        }
        guard context["favorites"] != nil else { return }
        UserDefaults.standard.set(context, forKey: Self.phoneKey)
        readFavourites()
    }

    /// What the iPhone sent last, as kept.
    var phone: [String: Any]? { UserDefaults.standard.dictionary(forKey: Self.phoneKey) }

    static func stop(_ d: [String: Any]) -> Stop? {
        guard let id = d["id"] as? String, let lat = d["lat"] as? Double, let lon = d["lon"] as? Double else { return nil }
        return Stop(id: id, name: d["name"] as? String ?? "", nameEnglish: d["name_en"] as? String ?? "",
                    street: d["street"] as? String ?? "", latitude: lat, longitude: lon)
    }

    // MARK: Nearby

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: problem = String(localized: "Allow location in Settings to see stops near you.")
        default: follow()
        }
    }

    /// While the app is open: your location as you walk (every 25 m), so the stop you reach comes up by itself.
    private func follow() {
        manager.distanceFilter = 25
        manager.startUpdatingLocation()
    }

    /// The stop you're at (within 70 m of it), if any: the home and the complication show it first.
    var hereStop: Stop? {
        guard WatchFlag.on(.stopHere), let u = location else { return nil }
        return nearby.lazy.map { ($0, Geo.distance(u.latitude, u.longitude, $0.latitude, $0.longitude)) }
            .filter { $0.1 < 70 }.min { $0.1 < $1.1 }?.0
    }

    func refreshNearby() { manager.requestLocation() }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let status = m.authorizationStatus
        MainActor.assumeIsolated {
            if status == .authorizedWhenInUse || status == .authorizedAlways { problem = nil; follow() }
            else if status == .denied { problem = String(localized: "Allow location in Settings to see stops near you.") }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        MainActor.assumeIsolated {
            location = c
            // the stops around you again only after you've moved 120 m (each update is 25 m)
            if let l = lastLoadAt, Geo.distance(l.latitude, l.longitude, c.latitude, c.longitude) < 120 { updateComplication(); return }
            lastLoadAt = c
            lastLookAt = c
            Task { await loadNearby(c) }
        }
    }

    /// Which way you face (degrees), while a trip is followed: the map turns with you.
    func compass(_ on: Bool) {
        if on, CLLocationManager.headingAvailable() { manager.headingFilter = 4; manager.startUpdatingHeading() }
        else { manager.stopUpdatingHeading(); heading = nil }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateHeading h: CLHeading) {
        let v = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        MainActor.assumeIsolated { heading = v }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { if location == nil { problem = String(localized: "Couldn't find where you are.") } }
    }

    private func loadNearby(_ c: CLLocationCoordinate2D) async {
        loadingNearby = true
        defer { loadingNearby = false }
        do {
            let found = try await closestStops(c)
            // nearest the point looked at first (you, or where you panned the map)
            let sorted = found.sorted { Geo.distance(c.latitude, c.longitude, $0.latitude, $0.longitude) < Geo.distance(c.latitude, c.longitude, $1.latitude, $1.longitude) }
            if sorted.map(\.id) != nearby.map(\.id) { nearby = sorted }  // the same stops: don't stir the map
            problem = nil
            await loadLines(nearby + favourites)
            nearby.removeAll { linesAt[$0.id]?.isEmpty == true }  // served by no line
            updateComplication()
        } catch {
            if nearby.isEmpty { problem = String(localized: "Couldn't reach OASA.") }
        }
    }

    /// The lines at these stops, side by side (a Watch on its own connection is slow one after another).
    func loadLines(_ stops: [Stop]) async {
        await withTaskGroup(of: (String, [StopLine]?).self) { group in
            for s in stops { group.addTask { [self] in (s.id, try? await self.fetch(s)) } }
            for await (id, l) in group {
                if let l { linesAt[id] = l; fetchedAt[id] = .now; offline.remove(id); SavedArrivals.save(l, stopID: id) }
                else if linesAt[id] == nil, let (l, at) = saved(id) { linesAt[id] = l; fetchedAt[id] = at; offline.insert(id) }
            }
        }
    }

    /// One stop's arrivals again (the stop on screen, every 15 s): its card and line pages both read it.
    func refresh(_ stop: Stop) async {
        if let l = try? await fetch(stop) {
            linesAt[stop.id] = l; fetchedAt[stop.id] = .now; offline.remove(stop.id); rescheduleAlerts(stop)
            SavedArrivals.save(l, stopID: stop.id)
        } else if let (l, at) = saved(stop.id), fetchedAt[stop.id] == nil || offline.contains(stop.id) || Date.now.timeIntervalSince(fetchedAt[stop.id]!) > 60 {
            // no connection (neither the Watch's nor the iPhone's): the last times seen, counting down
            linesAt[stop.id] = l; fetchedAt[stop.id] = at; offline.insert(stop.id)
        }
    }

    /// Stops showing saved times (no connection), not live ones: drawn orange, "No connection" under them.
    private(set) var offline: Set<String> = []

    // MARK: "Tap me when the bus is close"

    /// The alerts set, "stopID|line" → the stop's name: a tap on your wrist 2 minutes before the bus.
    private(set) var alerts: [String: String] = [:]
    static let alertLead = 2

    func hasAlert(_ line: String, at stop: Stop) -> Bool { alerts["\(stop.id)|\(line)"] != nil || phoneAlerts["\(stop.id)|\(line)"] != nil }

    /// Set or clear the alert for this line's next bus at the stop.
    func toggleAlert(_ line: StopLine, at stop: Stop) async {
        let key = "\(stop.id)|\(line.line)"
        if alerts[key] != nil || phoneAlerts[key] != nil {
            if let bus = phoneAlerts[key] { tellPhone(["op": "alert", "on": false, "bus": bus, "line": line.line, "stop": stop.id]); phoneAlerts[key] = nil }
            alerts[key] = nil
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [key])
            return
        }
        // the iPhone nearby: it follows the bus itself (its alert counts stops and reaches the Watch too)
        if WCSession.default.activationState == .activated, WCSession.default.isCompanionAppInstalled, let bus = line.vehicles.first {
            phoneAlerts[key] = bus
            tellPhone(["op": "alert", "on": true, "bus": bus, "line": line.line, "stop": stop.id, "stopName": title(stop)])
            return
        }
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        guard ok else { problem = String(localized: "Allow notifications for BusMakro in the Watch app on your iPhone."); return }
        alerts[key] = title(stop)
        schedule(line, stopID: stop.id, key: key)
    }

    /// Each fetch moves the alert to the bus's new time (a notification at the old one would be off).
    private func rescheduleAlerts(_ stop: Stop) {
        for l in linesAt[stop.id] ?? [] {
            let key = "\(stop.id)|\(l.line)"
            guard alerts[key] != nil else { continue }
            if l.arrivalsMinutes.isEmpty { alerts[key] = nil; continue }  // no bus now: nothing to tap for
            schedule(l, stopID: stop.id, key: key)
            if (l.arrivalsMinutes.first ?? 0) <= Self.alertLead { alerts[key] = nil }  // it fires now: done
        }
    }

    private func schedule(_ l: StopLine, stopID: String, key: String) {
        guard let m = l.arrivalsMinutes.first, let name = alerts[key] else { return }
        let c = UNMutableNotificationContent()
        c.title = String(localized: "\(l.line) is coming")
        c.body = m <= Self.alertLead ? String(localized: "At \(name) now") : String(localized: "At \(name) in \(Self.alertLead) minutes")
        c.sound = .default
        c.interruptionLevel = .timeSensitive
        let secs = max(1, Double(m - Self.alertLead) * 60)
        let r = UNNotificationRequest(identifier: key, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: secs, repeats: false))
        UNUserNotificationCenter.current().add(r)  // same identifier: replaces the one before
    }

    /// Minutes left now, from minutes said at the last fetch: OASA gives whole minutes, so without this
    /// the time stood still until the next refresh ("the buses never move").
    func minutesNow(_ m: Int, at stopID: String, now: Date = .now) -> Int {
        guard let t = fetchedAt[stopID] else { return m }
        return max(0, m - Int(now.timeIntervalSince(t) / 60))
    }

    /// The stops around a point you panned the map to (not only around you).
    func lookAround(_ c: CLLocationCoordinate2D) {
        if let o = lastLookAt, Geo.distance(o.latitude, o.longitude, c.latitude, c.longitude) < 300 { return }
        lastLookAt = c
        Task { await loadNearby(c) }
    }
    @ObservationIgnored private var lastLookAt: CLLocationCoordinate2D?
    @ObservationIgnored private var lastLoadAt: CLLocationCoordinate2D?

    /// The stops nearest a point: OASA's in Athens; elsewhere from the city's stop index in the app.
    private func closestStops(_ c: CLLocationCoordinate2D) async throws -> [Stop] {
        if City.current.isAthens { return try await oasa.closestStops(latitude: c.latitude, longitude: c.longitude, limit: 8) }
        if cityIndex?.city != City.current { cityIndex = StopIndex.bundled().map { (City.current, $0) } }
        guard let index = cityIndex?.index else { return [] }
        return index.stops.lazy
            .filter { abs($0.value.lat - c.latitude) < 0.008 && abs($0.value.lon - c.longitude) < 0.011 && !$0.value.lines.isEmpty }
            .map { (id: $0.key, e: $0.value, d: Geo.distance(c.latitude, c.longitude, $0.value.lat, $0.value.lon)) }
            .filter { $0.d < 800 }.sorted { $0.d < $1.d }.prefix(8)
            .map { Stop(id: $0.id, name: $0.e.name, nameEnglish: "", street: "", latitude: $0.e.lat, longitude: $0.e.lon) }
    }
    @ObservationIgnored private var cityIndex: (city: City, index: StopIndex)?

    /// The city the iPhone shows (Settings → City): switched to here as well, everything from it reloaded.
    func followPhoneCity() {
        guard let c = (phone?["city"] as? String).flatMap(City.init(rawValue:)), c != City.current, c != .citybus else { return }
        City.current = c
        UserDefaults.standard.set(c.rawValue, forKey: "city")
        nearby = []; linesAt = [:]; fetchedAt = [:]; usual = nil
        if let l = location { Task { await loadNearby(l) } }
    }

    /// Metres from you, or nil without a fix.
    func distance(to s: Stop) -> Double? {
        location.map { Geo.distance($0.latitude, $0.longitude, s.latitude, s.longitude) }
    }

    // MARK: A stop's lines

    /// The lines at a stop with their next arrivals, soonest first (lines with no bus on the way last).
    nonisolated func lines(at stop: Stop) async throws -> [StopLine] {
        try await City.current.stopLines(stop.id).sorted {
            ($0.arrivalsMinutes.first ?? .max) < ($1.arrivalsMinutes.first ?? .max)
        }
    }
}

/// Greek or Latin names, as on the iPhone: OASA's Greek name in Greek, its English one (or a
/// transliteration) otherwise.
enum WatchNames {
    /// The iPhone app's language when it sent one (so both show the same names), else the Watch's.
    static var greek: Bool {
        if let l = UserDefaults.standard.dictionary(forKey: "phoneFavourites")?["language"] as? String { return l.hasPrefix("el") }
        return Locale.preferredLanguages.first?.hasPrefix("el") ?? false
    }

    static func place(_ greekName: String, _ english: String?) -> String {
        if greek { return greekName }  // Greek capitals stay, as on the iPhone (OASA's have no accents)
        if let e = english, !e.isEmpty { return calm(e) }
        return calm(Translit.latin(greekName))
    }

    /// OASA's ALL CAPS in normal case, as on the iPhone ("SYNTAGMA" → "Syntagma"); acronyms stay.
    static func calm(_ s: String) -> String {
        s.split(separator: " ", omittingEmptySubsequences: false).map { w -> String in
            let word = String(w)
            guard word == word.uppercased(), word.contains(where: \.isLetter) else { return word }
            if acronyms.contains(word.filter(\.isLetter)) { return word }
            var out = "", start = true
            for c in word.lowercased() {
                out.append(start && c.isLetter ? Character(c.uppercased()) : c)
                if c.isLetter { start = false } else if "-(/.".contains(c) { start = true }
            }
            return out
        }.joined(separator: " ")
    }
    private static let acronyms: Set<String> = ["KTEL", "IKEA", "OAKA", "OTE", "OSE", "OASA", "OSETH", "ATM", "EKAB", "TEI", "IKA", "EOT", "DEI", "AB", "II", "III", "IV"]
}


/// The last arrivals fetched at each stop, kept on the Watch for when there's no connection: shown
/// counted down from when they were fetched (for up to an hour).
enum SavedArrivals {
    private struct Line: Codable { let line, name, nameEnglish, lineCode: String; let minutes: [Int] }
    private struct Entry: Codable { let at: Date; let lines: [Line] }
    private static var file: URL { URL.cachesDirectory.appendingPathComponent("savedArrivals.json") }
    private static func all() -> [String: Entry] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    static func save(_ lines: [StopLine], stopID: String) {
        var a = all().filter { Date.now.timeIntervalSince($0.value.at) < 3600 }
        a[stopID] = Entry(at: .now, lines: lines.map { Line(line: $0.line, name: $0.name, nameEnglish: $0.nameEnglish, lineCode: $0.lineCode, minutes: $0.arrivalsMinutes) })
        if let d = try? JSONEncoder().encode(a) { try? d.write(to: file, options: .atomic) }
    }

    /// The saved lines and when they were fetched, nil when there are none or they're over an hour old.
    static func load(stopID: String) -> ([StopLine], Date)? {
        guard let e = all()[stopID], Date.now.timeIntervalSince(e.at) < 3600 else { return nil }
        let gone = Int(Date.now.timeIntervalSince(e.at) / 60)
        let lines = e.lines.map { StopLine(line: $0.line, name: $0.name, nameEnglish: $0.nameEnglish, lineCode: $0.lineCode,
                                           routeCodes: [], arrivalsMinutes: $0.minutes.filter { $0 > gone }, vehicles: []) }
            .sorted { ($0.arrivalsMinutes.first ?? .max) < ($1.arrivalsMinutes.first ?? .max) }
        return (lines, e.at)
    }
}
