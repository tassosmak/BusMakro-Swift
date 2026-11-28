import BusMakroKit
import Foundation
import Observation
import SwiftUI
import UserNotifications
#if os(iOS)
import UIKit
#endif

/// Ways into the app from outside it: home screen quick actions, Siri and Shortcuts, Spotlight,
/// the Live Activity, and busmakro:// links. Each becomes an `AppLink`, which ContentView hands
/// to the model once it is ready.
enum AppLink: Equatable {
    case stop(String), line(String), station(String), search, favourites, nearby, plan, home, work
    /// A saved trip, planned from where you are now.
    case trip(String)
    /// A shared bus: its line, the stop it's heading to, the bus itself (both optional), opened and followed.
    case bus(line: String, stop: String?, bus: String?, stopName: String? = nil)
    /// A stop shared with a friend: the same web page as a shared bus (/b/), with only `stop`.
    case sharedStop(String, name: String? = nil)
    /// A place shared from a trip: the planner opens with it as the destination.
    case sharedPlace(lat: Double, lon: Double, name: String)
    /// A bus alert's notification tapped: that bus, once the alerts are back (iOS may have closed the app).
    case watched(String)

    /// Where shared links live: iOS opens them in the app when it's installed (associated domain),
    /// else the web page there says what to take and where to get the app.
    static let shareHost = "tassosmak.github.io"

    /// busmakro://stop/400022 · busmakro://line/040 · busmakro://search · busmakro://favourites
    init?(url: URL) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func q(_ k: String) -> String? { query.first { $0.name == k }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        // line, stop, station, trip and bus ids go into request paths: letters (Greek too), digits, - and _
        // only, short, so a crafted link can't point a request elsewhere ("../", "?", "%2F")
        func safe(_ s: String?) -> Bool {
            guard let s else { return true }
            // (and "." or ":" that other cities' ids may have, never "..")
            return s.count <= 24 && !s.contains("..") && s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-_.:".unicodeScalars.contains($0) }
        }
        let arg0 = url.pathComponents.dropFirst().first
        guard safe(q("line")), safe(q("stop")), safe(q("bus")), url.scheme != "busmakro" || safe(arg0) else { return nil }
        // https://tassosmak.github.io/b/?line=040&stop=60718&bus=44578 (a shared bus)
        if url.scheme == "https", url.host() == Self.shareHost, url.path().hasPrefix("/b") {
            // https://tassosmak.github.io/b/?stop=60718 (a shared stop: no line)
            // https://tassosmak.github.io/b/?to=37.97,23.73&name=Syntagma (a trip's destination)
            if let to = q("to") {
                let ll = to.split(separator: ",").compactMap { Double($0) }
                guard ll.count == 2 else { return nil }
                self = .sharedPlace(lat: ll[0], lon: ll[1], name: q("name") ?? ""); return
            }
            guard let line = q("line") else {
                guard let stop = q("stop") else { return nil }
                self = .sharedStop(stop, name: q("name")); return
            }
            self = .bus(line: line, stop: q("stop"), bus: q("bus")); return
        }
        guard url.scheme == "busmakro", let host = url.host() else { return nil }
        let arg = url.pathComponents.dropFirst().first ?? ""
        switch host {
        case "stop" where !arg.isEmpty: self = .stop(arg)
        case "line" where !arg.isEmpty:
            self = q("stop") != nil || q("bus") != nil ? .bus(line: arg, stop: q("stop"), bus: q("bus")) : .line(arg)
        case "station" where !arg.isEmpty: self = .station(arg)
        case "watched" where !arg.isEmpty: self = .watched(arg)
        case "search": self = .search
        case "favourites": self = .favourites
        case "nearby": self = .nearby
        case "plan": self = .plan
        case "home": self = .home
        case "work": self = .work
        case "trip" where !arg.isEmpty: self = .trip(arg)
        // busmakro://to?lat=37.97&lon=23.73&name=… (the share page's "Open in BusMakro" for a trip)
        case "to":
            guard let lat = q("lat").flatMap(Double.init), let lon = q("lon").flatMap(Double.init) else { return nil }
            self = .sharedPlace(lat: lat, lon: lon, name: q("name") ?? "")
        default: return nil
        }
    }

    var url: URL {
        switch self {
        case .stop(let id): URL(string: "busmakro://stop/\(id)")!
        case .line(let id): URL(string: "busmakro://line/\(id)")!
        case .watched(let bus): URL(string: "busmakro://watched/\(bus)")!
        case .bus(let line, let stop, let bus, let stopName):
            {
                var c = URLComponents(); c.scheme = "https"; c.host = Self.shareHost; c.path = "/b/"
                c.queryItems = [URLQueryItem(name: "line", value: line)] + [("stop", stop), ("name", stopName), ("bus", bus)].compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
                return c.url!
            }()
        case .sharedStop(let id, let name):
            {
                // the name too, for the web page a friend without the app sees ("Syntagma", not just 10361)
                var c = URLComponents(); c.scheme = "https"; c.host = Self.shareHost; c.path = "/b/"
                c.queryItems = [URLQueryItem(name: "stop", value: id)] + [name.map { URLQueryItem(name: "name", value: $0) }].compactMap { $0 }
                return c.url!
            }()
        case .sharedPlace(let lat, let lon, let name):
            {
                var c = URLComponents(); c.scheme = "https"; c.host = Self.shareHost; c.path = "/b/"
                c.queryItems = [URLQueryItem(name: "to", value: String(format: "%.5f,%.5f", lat, lon)), URLQueryItem(name: "name", value: name)]
                return c.url!
            }()
        case .station(let id): URL(string: "busmakro://station/\(id)")!
        case .search: URL(string: "busmakro://search")!
        case .favourites: URL(string: "busmakro://favourites")!
        case .nearby: URL(string: "busmakro://nearby")!
        case .plan: URL(string: "busmakro://plan")!
        case .home: URL(string: "busmakro://home")!
        case .work: URL(string: "busmakro://work")!
        case .trip(let id): URL(string: "busmakro://trip/\(id)")!
        }
    }
}

extension Model {
    /// What "Share" sends from a stop: its name and number, and the lines that stop there.
    func shareStopMessage(_ stop: Stop) -> (url: URL, text: String) {
        let lines = (stopScreen.lines ?? []).map(\.line).prefix(6)
        var text = String(localized: "Meet me at \(stop.title) (stop \(stop.id)).")
        if !lines.isEmpty { text += " " + String(localized: "Lines: \(lines.joined(separator: ", ")).") }
        return (AppLink.sharedStop(stop.id, name: stop.title).url, text)
    }

    /// "Report a problem": an email to the developer with what's on screen filled in, so a report
    /// says which line, stop and time without a screenshot and a guess.
    func reportURL() -> URL {
        var about: [String] = []
        switch screen {
        case .stop(let s): about.append("Stop: \(s.title) (\(s.id))")
        case .line(let id, _):
            about.append("Line: \(id)")
            if let sid = lineScreen.stop { about.append("Stop: \(lineScreen.detail?.stops[sid]?.name ?? "") (\(sid))") }
            if let b = pinned { about.append("Bus: \(b)") }
        default: break
        }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; f.timeZone = OASAClient.athens
        let info = Bundle.main.infoDictionary
        about.append("Time: \(f.string(from: Date())) (Athens)")
        about.append("App: \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))")
        #if os(iOS)
        about.append("iOS: \(UIDevice.current.systemVersion)")
        #endif
        let body = String(localized: "What's wrong? (for example: a time that's off, a bus that never came, a missing stop)") + "\n\n\n---\n" + about.joined(separator: "\n")
        var c = URLComponents(); c.scheme = "mailto"; c.path = "amakrostergios@icloud.com"
        c.queryItems = [URLQueryItem(name: "subject", value: "BusMakro: " + String(localized: "a problem")),
                        URLQueryItem(name: "body", value: body)]
        return c.url!
    }

    /// What "Share" sends from a line: the bus you're following (or the one asked for), the stop,
    /// and a sentence a friend can read without the app.
    func shareMessage(bus: String? = nil) -> (url: URL, text: String)? {
        guard case .line(let line, _) = screen else { return nil }
        let bus = bus ?? pinned
        let stopName = lineScreen.stop.flatMap { lineScreen.detail?.stops[$0]?.name }.map { Names.place($0, "") }
        let shown = lines.first { $0.id == line }?.id ?? line
        let wait = bus.flatMap { b in approaching.first { $0.vehicle.id == b } }.map { Int(($0.seconds / 60).rounded()) }
        var text = stopName.map { String(localized: "Take the \(shown) from \($0).") } ?? String(localized: "Take the \(shown).")
        if let bus { text += " " + String(localized: "Bus \(bus)") + (wait.map { ", " + String(localized: "about \($0) min away") } ?? "") + "." }
        return (AppLink.bus(line: line, stop: lineScreen.stop, bus: bus, stopName: stopName).url, text)
    }
}

/// The link waiting to be opened (set by intents and quick actions, which can arrive before the
/// window exists).
@MainActor @Observable
final class Links {
    static let shared = Links()
    var pending: AppLink?
}

extension Model {
    /// Find a stop by its id in what we already know: favourites, recents, nearby, the stop index.
    func knownStop(_ id: String) -> Stop? {
        if let s = (favourites + recents + stops).first(where: { $0.id == id }) { return s }
        if let e = stopIndex?.stops[id] {
            return Stop(id: id, name: e.name, nameEnglish: "", street: "", latitude: e.lat, longitude: e.lon)
        }
        return nil
    }

    /// At launch the line list may not be in yet: "X95" from a link is only matched to OASA's "Χ95"
    /// (Greek Χ) through it, so without it the line opened empty, as "not running".
    private func waitForLines() async {
        for _ in 0..<40 where lines.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
    }

    func follow(_ link: AppLink) async {
        switch link {
        case .stop(let id), .sharedStop(let id, _):
            // a link can arrive at launch, before the stop index has loaded: wait for it a little
            for _ in 0..<40 where knownStop(id) == nil { try? await Task.sleep(for: .milliseconds(250)) }
            if let s = knownStop(id) { searchActive = false; open(s) }
        case .line(let id):
            searchActive = false
            await waitForLines()
            openLine(id, at: nil)
        case .watched(let bus):
            // the alerts are picked up again at launch: wait for them a little
            for _ in 0..<20 where watches[bus] == nil { try? await Task.sleep(for: .milliseconds(250)) }
            guard let w = watches[bus] else { return }
            await follow(.bus(line: w.line, stop: w.kind == .ride ? nil : w.stop, bus: bus))
        case .bus(let line, let stopID, let bus, _):
            searchActive = false
            await waitForLines()
            var stop: Stop?
            if let stopID {
                for _ in 0..<40 where knownStop(stopID) == nil { try? await Task.sleep(for: .milliseconds(250)) }
                stop = knownStop(stopID)
            }
            // the line is open already with that bus on it: just follow it (opening it again unpinned
            // the bus, which ended its follow and Live Activity and started them anew)
            if case .line(let open, _) = screen, open == line, let bus, lineScreen.vehicles.contains(where: { $0.id == bus }) {
                if pinned != bus { pinned = bus }
                return
            }
            openLine(line, at: stop)
            // follow the bus as soon as the line has loaded it (it may have finished its trip by now)
            if let bus {
                for _ in 0..<60 {
                    guard case .line = screen else { return }
                    if lineScreen.detail != nil, lineScreen.vehicles.contains(where: { $0.id == bus }) { pinned = bus; return }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        case .station(let id):
            openStation(id)
        case .search:
            screen = .home
            searchActive = true
        case .favourites:
            screen = .home; homeTab = .favourites; searchActive = false
        case .nearby:
            screen = .home; homeTab = .nearby; searchActive = false
        case .plan:
            searchActive = false; showTrip = true
        case .home:
            takeMe(to: .home)
        case .work:
            takeMe(to: .work)
        case .sharedPlace(let lat, let lon, let name):
            searchActive = false
            tripTo = TripPlanner.Place(name: name.isEmpty ? String(localized: "Shared place") : name, lat: lat, lon: lon)
            showTrip = true
        case .trip(let id):
            searchActive = false
            if let t = savedTrips.first(where: { $0.id == id }) { pendingTrip = t }
            showTrip = true
        }
    }
}

#if os(iOS)
// MARK: Home screen quick actions (long-press the icon)

/// Your saved Home and Work, favourite stops, then Search (four is the most iOS shows).
@MainActor
enum QuickActions {
    static func update(favourites: [Stop], places: [SavedPlace]) {
        let trips = places.map { k in
            UIApplicationShortcutItem(type: k.rawValue, localizedTitle: k == .home ? String(localized: "Take Me Home") : String(localized: "Take Me to Work"),
                                      localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: k.icon), userInfo: nil)
        }
        var items = trips + favourites.prefix(3 - trips.count).map { s in
            UIApplicationShortcutItem(type: "stop", localizedTitle: s.title, localizedSubtitle: String(localized: "Stop \(s.id)"),
                                      icon: UIApplicationShortcutIcon(systemImageName: "star.fill"),
                                      userInfo: ["id": s.id as NSString])
        }
        items.append(UIApplicationShortcutItem(type: "search", localizedTitle: String(localized: "Search"), localizedSubtitle: nil,
                                               icon: UIApplicationShortcutIcon(type: .search), userInfo: nil))
        UIApplication.shared.shortcutItems = items
    }

    static func link(for item: UIApplicationShortcutItem) -> AppLink? {
        switch item.type {
        case "stop": (item.userInfo?["id"] as? String).map(AppLink.stop)
        case "search": .search
        case "home": .home
        case "work": .work
        default: nil
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NetworkDownload.register()  // the whole network on the phone, on Wi-Fi (before launch ends, as iOS requires)
        NetworkDownload.schedule()
        return true
    }

    /// Bus alerts also show while the app is open (without this, iOS drops them silently).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// A service notice tapped: the notice itself, on oasa.gr.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let s = response.notification.request.content.userInfo["link"] as? String, let u = URL(string: s), u.scheme == "https" {
            DispatchQueue.main.async { UIApplication.shared.open(u) }
        }
        // a bus alert's own notification ("almost here", "your stop is next", "leave now"): that bus, followed
        let id = response.notification.request.identifier
        for prefix in ["watch-", "ride-", "leave-", "boarded-", "missed-"] where id.hasPrefix(prefix) {
            let bus = String(id.dropFirst(prefix.count))
            DispatchQueue.main.async { Links.shared.pending = .watched(bus) }
        }
        // a commute reminder: its stop, in the app
        if let s = response.notification.request.content.userInfo["app"] as? String, let u = URL(string: s), let link = AppLink(url: u) {
            DispatchQueue.main.async { Links.shared.pending = link }
        }
        completionHandler()
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem, let link = QuickActions.link(for: item) {  // launched from a quick action
            MainActor.assumeIsolated { Links.shared.pending = link }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        let link = QuickActions.link(for: shortcutItem)
        MainActor.assumeIsolated { Links.shared.pending = link }
        completionHandler(link != nil)
    }
}
#endif
