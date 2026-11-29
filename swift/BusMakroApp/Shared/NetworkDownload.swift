import BackgroundTasks
import BusMakroKit
import Foundation
import Network

/// Keeps the whole of Athens's network on the phone: in the background, on Wi-Fi, about once a day
/// (routes and stops are asked for once a week; each day adds that weekday's timetables).
enum NetworkDownload {
    static let task = "com.tassosmak.busmakro.network"
    static let lastKey = "networkDownloaded"
    static var last: Date? { UserDefaults.standard.object(forKey: lastKey) as? Date }

    /// Before the app finishes launching (iOS requires it).
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: task, using: nil) { t in
            guard let t = t as? BGProcessingTask else { t.setTaskCompleted(success: false); return }
            let work = Task {
                let ok = await run()
                t.setTaskCompleted(success: ok)
                schedule()
            }
            t.expirationHandler = { work.cancel() }
        }
    }

    /// Asks iOS for the next run (it picks when: usually on Wi-Fi, often charging, overnight).
    static func schedule() {
        let r = BGProcessingTaskRequest(identifier: task)
        r.requiresNetworkConnectivity = true
        r.requiresExternalPower = true  // hundreds of requests: while it charges (usually overnight), never on battery
        r.earliestBeginDate = (last ?? .distantPast).addingTimeInterval(20 * 3600)
        try? BGTaskScheduler.shared.submit(r)
    }

    /// Downloads it now, only on Wi-Fi (not mobile data, not Low Data Mode). Athens only (OASA's data).
    @discardableResult
    static func run(anyNetwork: Bool = false) async -> Bool {
        guard City.current.isAthens else { return true }
        if !anyNetwork, await !onWiFi() { return false }
        let (n, total) = await OASAClient().downloadNetwork { Task.isCancelled }
        // done only when nearly every line came in whole (cut short, it's tried again at the next chance)
        let ok = total > 0 && Double(n) >= Double(total) * 0.9
        if ok { UserDefaults.standard.set(Date(), forKey: lastKey) }
        return ok
    }

    private static func onWiFi() async -> Bool {
        await withCheckedContinuation { c in
            let m = NWPathMonitor()
            let once = NSLock(); nonisolated(unsafe) var done = false
            m.pathUpdateHandler = { p in
                once.lock(); defer { once.unlock() }
                guard !done else { return }  // a second update before the cancel lands: resuming twice crashes
                done = true
                m.cancel()
                c.resume(returning: p.status == .satisfied && !p.isExpensive && !p.isConstrained)
            }
            m.start(queue: DispatchQueue(label: "wifi-check"))
        }
    }
}
