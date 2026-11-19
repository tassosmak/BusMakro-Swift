import BusMakroKit
import Foundation

/// A value built once per city (bundled files: stations, lines, accessibility), so switching city in
/// Settings, or at the first launch from where you are, loads the new city's instead of keeping the
/// first one's for the whole run (a `static let` did).
enum CityMemo {
    nonisolated(unsafe) private static var store: [String: Any] = [:]
    private static let lock = NSLock()

    static func value<T>(_ key: String, _ make: () -> T) -> T {
        let k = City.current.rawValue + "." + key
        lock.lock()
        if let v = store[k] as? T { lock.unlock(); return v }
        lock.unlock()
        let v = make()
        lock.lock(); store[k] = v; lock.unlock()
        return v
    }
}
