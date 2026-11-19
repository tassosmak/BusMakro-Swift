import BusMakroKit
import Foundation

/// Your favourites on all your devices, through iCloud (key-value storage: no account to make, no
/// server; it rides on the Apple ID): favourite stops and lines, their nicknames, Home and Work, and
/// saved trips. Each stays where it always was in UserDefaults; this keeps a copy in iCloud and
/// brings in what another device changed. The newer side wins, key by key.
@MainActor
final class CloudSync {
    static let shared = CloudSync()
    private let cloud = NSUbiquitousKeyValueStore.default
    private let local = UserDefaults.standard
    private var applying = false

    /// What's synced: this city's lists (each city its own), and the names and places.
    private var keys: [String] {
        ["favorites", "favoriteLines", "savedTrips"].map { City.current.key($0) } + ["nicknames"] + SavedPlace.allCases.map(\.rawValue)
    }

    /// At launch: bring the two sides together, then follow changes on both.
    func start() {
        cloud.synchronize()
        for k in keys { merge(k) }
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud, queue: .main) { [weak self] note in
            let changed = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            MainActor.assumeIsolated { self?.pull(changed) }
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: local, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pushChanged() }
        }
    }

    /// The city switched: its own lists, brought together with iCloud's.
    func cityChanged() { for k in keys { merge(k) } }

    private func stamp(_ k: String) -> String { k + "#t" }

    /// One key at launch: the newer side wins (a device that never synced takes the cloud's).
    private func merge(_ k: String) {
        let c = cloud.object(forKey: k), l = local.object(forKey: k)
        let ct = cloud.double(forKey: stamp(k)), lt = local.double(forKey: stamp(k))
        if let c, l == nil || ct > lt { write(k, c, at: ct) }
        else if let l, c == nil || lt > ct { push(k, l, at: lt > 0 ? lt : Date().timeIntervalSince1970) }
    }

    /// Another device changed these: take them, and show them.
    private func pull(_ changed: [String]) {
        var any = false
        for k in changed where keys.contains(k) {
            let ct = cloud.double(forKey: stamp(k))
            guard ct >= local.double(forKey: stamp(k)) else { continue }  // ours is newer: it goes up next
            if let v = cloud.object(forKey: k) { write(k, v, at: ct) } else { applying = true; local.removeObject(forKey: k); applying = false }
            any = true
        }
        if any { Model.live?.reloadSaved() }
    }

    /// Something changed here: send up the keys that differ from the cloud's copy.
    private func pushChanged() {
        guard !applying else { return }
        for k in keys {
            let l = local.object(forKey: k), c = cloud.object(forKey: k)
            if !same(l, c) {
                if let l { push(k, l, at: Date().timeIntervalSince1970) } else { cloud.removeObject(forKey: k); cloud.set(Date().timeIntervalSince1970, forKey: stamp(k)) }
            }
        }
    }

    private func write(_ k: String, _ v: Any, at t: Double) {
        applying = true
        local.set(v, forKey: k); local.set(t, forKey: stamp(k))
        applying = false
    }

    private func push(_ k: String, _ v: Any, at t: Double) {
        cloud.set(v, forKey: k); cloud.set(t, forKey: stamp(k))
        applying = true; local.set(t, forKey: stamp(k)); applying = false
    }

    private func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): true
        case let (x as NSObject, y as NSObject): x.isEqual(y)
        default: false
        }
    }
}
