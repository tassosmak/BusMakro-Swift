#if os(iOS)
import BusMakroKit
import Foundation
import WatchConnectivity

/// Your favourite stops and their nicknames, sent to BusMakro on your Apple Watch (WatchConnectivity).
///
/// iCloud key-value storage alone wasn't enough: on the Watch it can take a long time, or never come,
/// for an app just installed. This sends them straight from the iPhone as the "application context"
/// (only the latest copy is kept, and the Watch gets it the next time it can, even if it was asleep),
/// at launch and whenever favourites or nicknames change.
final class WatchSync: NSObject, WCSessionDelegate {
    static let shared = WatchSync()
    private var lastSent: NSDictionary?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.send()
        }
    }

    /// What the Watch needs: the stops as the iPhone keeps them, and the nicknames.
    private var payload: [String: Any] {
        ["favorites": UserDefaults.standard.array(forKey: "favorites") ?? [],
         "nicknames": UserDefaults.standard.dictionary(forKey: "nicknames") ?? [:],
         "favoriteLines": UserDefaults.standard.stringArray(forKey: City.athens.key("favoriteLines")) ?? []]
    }

    func send() {
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        let p = payload as NSDictionary
        guard p != lastSent else { return }  // UserDefaults changes for many reasons: send only when ours did
        do { try s.updateApplicationContext(payload); lastSent = p } catch { print("Watch sync failed: \(error)") }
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

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { self.send() }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }  // a new Watch paired: talk to it
    func sessionWatchStateDidChange(_ session: WCSession) { DispatchQueue.main.async { self.lastSent = nil; self.send() } }
}
#endif
