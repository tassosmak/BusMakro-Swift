import Foundation

/// How the connection has been doing: the last few requests' outcomes. A weak signal often still looks
/// "online" to the phone (the path is up, nothing gets through), so this is judged from what happened.
public enum NetHealth {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var recent: [(ok: Bool, seconds: Double)] = []

    static func record(ok: Bool, seconds: Double) {
        lock.lock(); defer { lock.unlock() }
        recent.append((ok, seconds))
        if recent.count > 6 { recent.removeFirst(recent.count - 6) }
    }

    /// The signal is weak: a recent request failed, or answers have been slow (over 2.5 s typically).
    public static var weak: Bool {
        lock.lock(); defer { lock.unlock() }
        guard recent.count >= 2 else { return false }
        if recent.suffix(3).contains(where: { !$0.ok }) { return true }
        let times = recent.map(\.seconds).sorted()
        return times[times.count / 2] > 2.5
    }

    /// Times a request and records how it went (a cancelled one says nothing about the signal).
    static func measure<T>(_ work: () async throws -> T) async throws -> T {
        let start = Date()
        do {
            let r = try await work()
            record(ok: true, seconds: Date().timeIntervalSince(start))
            return r
        } catch {
            // only the connection's failures count: a server answering 404 or 500 got through fine
            if let e = error as? URLError, OASAClient.offline(e) { record(ok: false, seconds: Date().timeIntervalSince(start)) }
            else if !(error is CancellationError), (error as? URLError)?.code != .cancelled { record(ok: true, seconds: Date().timeIntervalSince(start)) }
            throw error
        }
    }
}
