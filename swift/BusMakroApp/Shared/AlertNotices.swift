import BackgroundTasks
import BusMakroKit
import Foundation
import UserNotifications

/// A notification when OASA posts a new notice about a line you use (a favourite line, or one that
/// stops at a favourite stop), or a strike. Checked when the app opens and, a few times a day, in the
/// background (as often as iOS allows). Never asks for permission itself: bus alerts do that.
enum AlertNotices {
    static let task = "com.tassosmak.busmakro.alerts"
    static let enabledKey = "alertNotices"
    private static let seenKey = "seenAlerts"

    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// The lines you use: favourite lines, and the lines at your favourite stops.
    @MainActor static func watchedLines() -> Set<String> {
        var out = Set(UserDefaults.standard.stringArray(forKey: City.current.key("favoriteLines")) ?? [])
        if let index = StopIndex.cached() {
            for s in Model.loadStops("favorites") { out.formUnion(index.stops[s.id]?.lines ?? []) }
        }
        return out
    }

    /// Notify about the alerts not seen before that touch `watched` (strikes always).
    static func check(_ alerts: [ServiceAlert], watched: Set<String>) async {
        guard Flags.on(.noticeNotifications), Flags.on(.serviceAlerts) else { return }
        let d = UserDefaults.standard
        let first = d.stringArray(forKey: seenKey) == nil
        var seen = Set(d.stringArray(forKey: seenKey) ?? [])
        let fresh = alerts.filter { !seen.contains($0.id) }
        seen.formUnion(alerts.map(\.id))
        d.set(Array(seen.suffix(300)), forKey: seenKey)
        // the first time: what's already posted isn't news
        guard !first, enabled else { return }
        // strikes and whole-network notices reach everyone; a line's notice, those who use it
        let mine = fresh.filter { $0.strike || $0.lines.isEmpty || !$0.lines.isDisjoint(with: watched) }
        guard !mine.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        for a in mine.prefix(3) {
            let c = UNMutableNotificationContent()
            let affected = a.lines.intersection(watched).sorted()
            c.title = a.strike ? String(localized: "Strike")
                : a.lines.isEmpty ? String(localized: "Service notice")
                : affected.count == 1 ? String(localized: "Line \(affected[0])")
                : String(localized: "Lines \(affected.prefix(4).joined(separator: ", "))")
            c.body = a.title
            c.sound = .default
            c.threadIdentifier = "service-alerts"
            c.userInfo = ["link": a.link]
            try? await center.add(UNNotificationRequest(identifier: "alert-" + a.id, content: c, trigger: nil))
        }
    }

    /// In the background: fetch the notices and notify (lines known from the saved stop index).
    static func background() async {
        let watched = await watchedLines()
        guard enabled, City.current.isAthens else { return }  // OASA's notices are Athens's
        let known = Set((StopIndex.cached()?.stops.values.flatMap(\.lines)) ?? [])
        let alerts = await Alerts.fetch(known: known)
        await check(alerts, watched: watched)
    }

    /// Asks iOS to wake the app for a check (from 90 minutes on; iOS picks when).
    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: task)
        r.earliestBeginDate = Date().addingTimeInterval(90 * 60)  // as often as iOS allows (it decides)
        try? BGTaskScheduler.shared.submit(r)
    }
}
